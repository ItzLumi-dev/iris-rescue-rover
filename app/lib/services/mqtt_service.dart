import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:mqtt_client/mqtt_client.dart';
import '../constants/mqtt_config.dart';
import '../models/terminal_log.dart';
import 'mqtt_client_factory.dart';

enum MqttStatus { disconnected, connecting, connected, error }

enum TempStatus { normal, hangat, bahaya }

class MqttService extends ChangeNotifier {
  MqttClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _updatesSub;
  MqttStatus _connectionStatus = MqttStatus.disconnected;
  bool _isDisposed = false;

  // ESP32 Online / Watchdog state
  bool _isEspOnline = false;
  Timer? _espWatchdogTimer;

  // Telemetry state (parsed from troublemaker/robot/suhu CSV)
  double _temperature = 0.0;
  double _ambientTemperature = 0.0;
  final List<double> _tempHistory = [];
  String _rtcTime = '--:--:--';
  String _sdLogFile = '/log?.csv';
  int _wifiRssi = 0;

  // Component Health (stMLX, stRTC, stSD, stOLED)
  bool _stMlx = false;
  bool _stRtc = false;
  bool _stSd = false;
  bool _stOled = false;
  bool _hasComponentError = false;

  // GARUDA Operation MCC Checkpoint state
  bool _mccHotspotSent = false;
  bool _mccVictimSent = false;
  bool _mccRescueSent = false;
  String _lastMccStatus = 'STANDBY';

  // ESP32-CAM URL (manual edit, terpisah dari MQTT robot)
  String _cameraStreamUrl = MqttConfig.defaultCameraUrl;
  final bool _camUrlFromMqtt = false;

  // Real RTT Ping-Pong
  int _pingMs = 0;
  Timer? _pingTimer;
  Timer? _reconnectTimer;

  // Motor & Servo state + 250ms Heartbeat for ESP32 700ms Watchdog
  int _currentSpeed = 172;
  String? _activeMotorCmd;
  String? _activeServoCmd;
  String _activeDriveCommand = 'STANDBY';
  String _gripperStatus = 'SIAP';
  final double _gripperPitch = 90.0;
  int _armAngle = 180;
  int _gripAngle = 180;
  bool _fbHotspotSent = false;
  int _fbToastNonce = 0;
  double _tempDangerLimit = 40.0;
  Timer? _heartbeatTimer;

  // Terminal Logs (max 18 lines)
  final List<TerminalLog> _terminalLogs = [];

  // Getters
  MqttStatus get connectionStatus => _connectionStatus;
  bool get isEspOnline => _isEspOnline;
  double get temperature => _temperature;
  double get ambientTemperature => _ambientTemperature;
  List<double> get tempHistory => List.unmodifiable(_tempHistory);
  String get rtcTime => _rtcTime;
  String get sdLogFile => _sdLogFile;
  int get wifiRssi => _wifiRssi;

  bool get stMlx => _stMlx;
  bool get stRtc => _stRtc;
  bool get stSd => _stSd;
  bool get stOled => _stOled;
  bool get hasComponentError => _hasComponentError;

  bool get mccHotspotSent => _mccHotspotSent;
  bool get mccVictimSent => _mccVictimSent;
  bool get mccRescueSent => _mccRescueSent;
  String get lastMccStatus => _lastMccStatus;

  String get cameraStreamUrl => _cameraStreamUrl;
  bool get camUrlFromMqtt => _camUrlFromMqtt;

  int get pingMs => _pingMs;
  int get currentSpeed => _currentSpeed;
  String get activeDriveCommand => _activeDriveCommand;
  String get gripperStatus => _gripperStatus;
  double get gripperPitch => _gripperPitch;
  int get armAngle => _armAngle;
  int get gripAngle => _gripAngle;
  bool get fbHotspotSent => _fbHotspotSent;
  int get fbToastNonce => _fbToastNonce;
  double get tempDangerLimit => _tempDangerLimit;
  List<TerminalLog> get terminalLogs => List.unmodifiable(_terminalLogs);

  String get diagnosticStatus {
    if (!_isEspOnline) return 'ESP32:OFFLINE';
    return 'MLX:${_stMlx ? "OK" : "ERR"} '
        'RTC:${_stRtc ? "OK" : "ERR"} '
        'SD:${_stSd ? "OK" : "ERR"} '
        'OLED:${_stOled ? "OK" : "ERR"}';
  }

  TempStatus get tempStatus {
    if (_temperature < 35.0) return TempStatus.normal;
    if (_temperature < _tempDangerLimit) return TempStatus.hangat;
    return TempStatus.bahaya;
  }

  String get tempStatusLabel {
    final lim = _tempDangerLimit.toStringAsFixed(1);
    switch (tempStatus) {
      case TempStatus.normal:
        return 'Normal (< 35°C)';
      case TempStatus.hangat:
        return 'Waspada (35-${lim}°C)';
      case TempStatus.bahaya:
        return 'HOTSPOT (≥ ${lim}°C)!';
    }
  }

  MqttService({bool autoConnect = true}) {
    _addLog('SYS: Iris ESP32 GARUDA Remote initialized.', LogType.info);
    if (autoConnect) {
      connect();
    }
  }

  String _getTimeStr() {
    return DateFormat('HH:mm:ss.SSS').format(DateTime.now());
  }

  void _addLog(String message, LogType type) {
    final log = TerminalLog(
      timestamp: '[${_getTimeStr()}]',
      message: message,
      type: type,
    );
    _terminalLogs.add(log);
    while (_terminalLogs.length > 18) {
      _terminalLogs.removeAt(0);
    }
    notifyListeners();
  }

  void clearTerminal() {
    _terminalLogs.clear();
    _addLog('TERMINAL LOG CLEARED. SD RECORDING PERSISTS.', LogType.rx);
    notifyListeners();
  }

  void setCameraStreamUrl(String url) {
    final cleaned = url.trim();
    if (cleaned.isEmpty) return;
    _cameraStreamUrl = cleaned;
    _addLog('CAM > Stream URL set: $cleaned', LogType.info);
    notifyListeners();
  }

  Future<void> connect() async {
    if (_connectionStatus == MqttStatus.connecting ||
        _connectionStatus == MqttStatus.connected) {
      return;
    }

    _connectionStatus = MqttStatus.connecting;
    const wssUrl = 'wss://${MqttConfig.broker}${MqttConfig.websocketPath}';
    _addLog('CON > Connecting to $wssUrl:${MqttConfig.port}...', LogType.info);
    notifyListeners();

    await _updatesSub?.cancel();
    _updatesSub = null;
    _client?.disconnect();

    final clientId = 'IrisRobot_${Random().nextInt(999999)}';
    _client = createMqttWssClient(
      wssUrl: wssUrl,
      clientId: clientId,
      port: MqttConfig.port,
    );

    _client!.keepAlivePeriod = 10;
    _client!.autoReconnect = true;
    _client!.resubscribeOnAutoReconnect = true;
    _client!.logging(on: false);

    _client!.onConnected = _onConnected;
    _client!.onDisconnected = _onDisconnected;
    _client!.onAutoReconnect = _onAutoReconnect;
    _client!.onAutoReconnected = _onAutoReconnected;

    // LWT: jika aplikasi crash/putus saat tombol ditekan, broker otomatis hentikan robot!
    final connMessage = MqttConnectMessage()
        .withClientIdentifier(clientId)
        .authenticateAs(MqttConfig.username, MqttConfig.password)
        .startClean()
        .withWillTopic(MqttConfig.topicControl)
        .withWillMessage(MqttConfig.cmdEmergencyStop)
        .withWillQos(MqttQos.atLeastOnce);
    _client!.connectionMessage = connMessage;

    try {
      await _client!.connect(MqttConfig.username, MqttConfig.password);
      if (_client!.connectionStatus?.state != MqttConnectionState.connected) {
        final returnCode = _client!.connectionStatus?.returnCode;
        _connectionStatus = MqttStatus.error;
        _addLog('ERR > Broker rejected connection ($returnCode)', LogType.error);
        _client!.disconnect();
        notifyListeners();
        _scheduleReconnect();
      }
    } catch (e) {
      _connectionStatus = MqttStatus.error;
      _addLog('ERR > Connection failed: $e', LogType.error);
      _client?.disconnect();
      notifyListeners();
      _scheduleReconnect();
    }
  }

  void _onConnected() {
    _connectionStatus = MqttStatus.connected;
    _addLog('CON > EMQX WSS Connected (${MqttConfig.broker})', LogType.rx);

    _subscribe(MqttConfig.topicTelemetry);
    _subscribe(MqttConfig.topicDiag);
    _subscribe(MqttConfig.topicStatus);
    _subscribe(MqttConfig.topicPong);
    _subscribe(MqttConfig.topicMissionStatus);

    _updatesSub?.cancel();
    _updatesSub = _client!.updates?.listen(_onMessageReceived);

    // Sinkronkan nilai PWM awal ke ESP32 (retain: true)
    publish(
      MqttConfig.topicSpeed,
      _currentSpeed.toString(),
      qos: MqttQos.atLeastOnce,
      retain: true,
    );

    _startPingTimer();
    notifyListeners();
  }

  void _onDisconnected() {
    if (_isDisposed) return;
    _connectionStatus = MqttStatus.disconnected;
    _stopPingTimer();
    _clearAllActiveControls();
    _setEspOnline(false);
    _addLog('CON > MQTT WSS Disconnected.', LogType.error);
    notifyListeners();
    _scheduleReconnect();
  }

  void _onAutoReconnect() {
    if (_isDisposed) return;
    _connectionStatus = MqttStatus.connecting;
    _addLog('CON > Auto-reconnecting to EMQX Broker...', LogType.info);
    notifyListeners();
  }

  void _onAutoReconnected() {
    if (_isDisposed) return;
    _connectionStatus = MqttStatus.connected;
    _addLog('CON > Auto-reconnected to EMQX Broker!', LogType.rx);
    _startPingTimer();
    notifyListeners();
  }

  void _scheduleReconnect() {
    if (_isDisposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 4), () {
      if (!_isDisposed && _connectionStatus != MqttStatus.connected) {
        connect();
      }
    });
  }

  void _subscribe(String topic) {
    if (_client?.connectionStatus?.state == MqttConnectionState.connected) {
      _client!.subscribe(topic, MqttQos.atLeastOnce);
      _addLog('SUB < $topic', LogType.rx);
    }
  }

  void _setEspOnline(bool online) {
    if (_isEspOnline == online) return;
    _isEspOnline = online;
    if (!online) {
      _pingMs = 0;
      _wifiRssi = 0;
      _stMlx = false;
      _stRtc = false;
      _stSd = false;
      _stOled = false;
      _clearAllActiveControls();
    }
    notifyListeners();
  }

  void _resetEspWatchdog() {
    _espWatchdogTimer?.cancel();
    _espWatchdogTimer = Timer(const Duration(seconds: 4), () {
      if (_isEspOnline) {
        _addLog('WARN > ESP32 Timeout (>4s tanpa telemetri)', LogType.error);
        _setEspOnline(false);
      }
    });
  }

  void _onMessageReceived(List<MqttReceivedMessage<MqttMessage>> messages) {
    for (final message in messages) {
      final topic = message.topic;
      final pubMessage = message.payload as MqttPublishMessage;
      final payload =
          MqttPublishPayload.bytesToStringAsString(pubMessage.payload.message)
              .trim();

      // 1. Status LWT ESP32 (ONLINE / OFFLINE)
      if (topic == MqttConfig.topicStatus) {
        if (payload == 'ONLINE') {
          _setEspOnline(true);
          _resetEspWatchdog();
          _addLog('RX < ESP32 ONLINE (LWT Verified)', LogType.rx);
          publish(
            MqttConfig.topicSpeed,
            _currentSpeed.toString(),
            qos: MqttQos.atLeastOnce,
            retain: true,
            silent: true,
          );
        } else {
          _espWatchdogTimer?.cancel();
          _setEspOnline(false);
          _addLog('RX < ESP32 OFFLINE (LWT Triggered)', LogType.error);
        }
        continue;
      }

      // 2. Real RTT Pong Reply
      if (topic == MqttConfig.topicPong) {
        final sentTs = int.tryParse(payload);
        if (sentTs != null) {
          final rtt = DateTime.now().millisecondsSinceEpoch - sentTs;
          _pingMs = max(1, rtt);
        }
        _setEspOnline(true);
        _resetEspWatchdog();
        notifyListeners();
        continue;
      }

      // 3. Firebase MCC Checkpoint Confirmation from ESP32
      if (topic == MqttConfig.topicMissionStatus) {
        _lastMccStatus = payload;
        final isOk = payload.contains('=OK');
        _addLog('MCC < $payload', isOk ? LogType.rx : LogType.error);
        if (payload.contains('HOTSPOT=OK')) _mccHotspotSent = true;
        if (payload.contains('VICTIM=OK')) _mccVictimSent = true;
        if (payload.contains('RESCUE=OK')) _mccRescueSent = true;
        if (payload.contains('RESET=OK')) {
          _mccHotspotSent = false;
          _mccVictimSent = false;
          _mccRescueSent = false;
        }
        notifyListeners();
        continue;
      }

      // 4. Diagnostik & Derajat Servo + Firebase Status (robot_v2)
      if (topic == MqttConfig.topicDiag) {
        _setEspOnline(true);
        _resetEspWatchdog();

        final sdMatch = RegExp(r'SD:(\w+)').firstMatch(payload);
        final rtcMatch = RegExp(r'RTC:(\w+)').firstMatch(payload);
        final armMatch = RegExp(r'ARM:(\d+)').firstMatch(payload);
        final gripMatch = RegExp(r'GRIP:(\d+)').firstMatch(payload);
        final fbMatch = RegExp(r'FB:(\d)').firstMatch(payload);
        final limMatch = RegExp(r'LIM:(\d+(?:\.\d+)?)').firstMatch(payload);

        if (sdMatch != null) _stSd = sdMatch.group(1) == 'OK';
        if (rtcMatch != null) _stRtc = rtcMatch.group(1) == 'OK';
        if (armMatch != null) {
          _armAngle = int.tryParse(armMatch.group(1)!) ?? _armAngle;
        }
        if (gripMatch != null) {
          _gripAngle = int.tryParse(gripMatch.group(1)!) ?? _gripAngle;
        }
        if (fbMatch != null) {
          final fbNow = fbMatch.group(1) == '1';
          if (fbNow && !_fbHotspotSent) {
            _fbToastNonce++;
            _mccHotspotSent = true;
            _addLog('FIREBASE > Hotspot {"hotspot":true} terkirim!', LogType.rx);
          }
          _fbHotspotSent = fbNow;
        }
        if (limMatch != null) {
          final parsedLim = double.tryParse(limMatch.group(1)!);
          if (parsedLim != null && parsedLim >= 25.0 && parsedLim <= 100.0) {
            _tempDangerLimit = parsedLim;
          }
        }
        notifyListeners();
        continue;
      }

      // 5. Telemetry CSV (troublemaker/robot/suhu)
      if (topic == MqttConfig.topicTelemetry) {
        _handleTelemetryCsv(payload);
        continue;
      }
    }
  }

  void _handleTelemetryCsv(String payload) {
    _setEspOnline(true);
    _resetEspWatchdog();

    final p = payload.split(',');
    if (p.isEmpty) return;

    // Mode Error Hardware: E,stMLX,stRTC,stSD,stOLED,waktuRTC
    if (p[0].trim() == 'E') {
      _stMlx = p.length > 1 && p[1].trim() == '1';
      _stRtc = p.length > 2 && p[2].trim() == '1';
      _stSd = p.length > 3 && p[3].trim() == '1';
      _stOled = p.length > 4 && p[4].trim() == '1';
      if (p.length > 5 && p[5].trim().isNotEmpty) {
        _rtcTime = p[5].trim();
      }
      if (!_hasComponentError) {
        _hasComponentError = true;
        _addLog('ERR > Komponen ESP32 Error/Lepas ($diagnosticStatus)', LogType.error);
      }
      notifyListeners();
      return;
    }

    if (_hasComponentError) {
      _hasComponentError = false;
      _addLog('SYS > Semua komponen ESP32 kembali NORMAL.', LogType.rx);
    }

    final sObj = double.tryParse(p[0].trim());
    final sAmb = p.length > 1 ? double.tryParse(p[1].trim()) : null;
    if (sObj != null) {
      _temperature = sObj;
      _tempHistory.add(sObj);
      if (_tempHistory.length > 30) {
        _tempHistory.removeAt(0);
      }
    }
    if (sAmb != null) {
      _ambientTemperature = sAmb;
    }
    if (p.length > 2 && p[2].trim().isNotEmpty) {
      _rtcTime = p[2].trim();
    }
    if (p.length > 3 && p[3].trim().isNotEmpty) {
      final newFile = p[3].trim();
      if (newFile != _sdLogFile) {
        _sdLogFile = newFile;
        _addLog('SD < Active Log File: $_sdLogFile', LogType.info);
      }
    }
    if (p.length > 4) {
      final code = p[4].trim();
      if (code == '-1') {
        _addLog('SYS < ESP32 Recovered from Wi-Fi drop.', LogType.info);
      } else if (code == '3') {
        _addLog('SYS < ESP32 Recovered from MQTT drop.', LogType.info);
      }
    }

    _stMlx = p.length > 5 ? p[5].trim() == '1' : true;
    _stRtc = p.length > 6 ? p[6].trim() == '1' : true;
    _stSd = p.length > 7 ? p[7].trim() == '1' : true;
    _stOled = p.length > 8 ? p[8].trim() == '1' : true;

    // Extended GARUDA fields (index 9..12)
    if (p.length > 9) {
      final rssi = int.tryParse(p[9].trim());
      if (rssi != null) _wifiRssi = rssi;
    }
    if (p.length > 12) {
      _mccHotspotSent = p[10].trim() == '1';
      _mccVictimSent = p[11].trim() == '1';
      _mccRescueSent = p[12].trim() == '1';
    }

    notifyListeners();
  }

  // Publish helper
  void publish(
    String topic,
    String message, {
    MqttQos qos = MqttQos.atMostOnce,
    bool retain = false,
    bool silent = false,
  }) {
    if (_client?.connectionStatus?.state != MqttConnectionState.connected) {
      if (!silent) {
        _addLog('WARN > Cannot send $message (MQTT offline)', LogType.error);
      }
      return;
    }

    final builder = MqttClientPayloadBuilder();
    builder.addString(message);
    _client!.publishMessage(topic, qos, builder.payload!, retain: retain);

    if (!silent) {
      _addLog('TX > $topic: $message', LogType.tx);
    }
  }

  // Heartbeat PING every 2 seconds to keep robot_v2 6000ms watchdog alive
  void _startPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_connectionStatus == MqttStatus.connected) {
        publish(
          MqttConfig.topicControl,
          'PING',
          qos: MqttQos.atMostOnce,
          silent: true,
        );
      }
    });
  }

  void _stopPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  // Heartbeat 250ms while holding drive/servo buttons (keeps ESP32 700ms watchdog alive)
  void _syncHeartbeat() {
    final hasActive = _activeMotorCmd != null || _activeServoCmd != null;
    if (hasActive && _heartbeatTimer == null) {
      _heartbeatTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_connectionStatus != MqttStatus.connected) {
          _clearAllActiveControls();
          return;
        }
        if (_activeMotorCmd != null) {
          publish(
            MqttConfig.topicControl,
            _activeMotorCmd!,
            qos: MqttQos.atMostOnce,
            silent: true,
          );
        }
        if (_activeServoCmd != null) {
          publish(
            MqttConfig.topicControl,
            _activeServoCmd!,
            qos: MqttQos.atMostOnce,
            silent: true,
          );
        }
      });
    } else if (!hasActive && _heartbeatTimer != null) {
      _heartbeatTimer?.cancel();
      _heartbeatTimer = null;
    }
  }

  void _clearAllActiveControls() {
    _activeMotorCmd = null;
    _activeServoCmd = null;
    _syncHeartbeat();
  }

  // Drive Controls (D-Pad / Joystick)
  void sendDriveCommand(String cmd) {
    if (_activeMotorCmd == cmd) return;
    _activeMotorCmd = cmd;
    _activeDriveCommand = cmd;
    publish(MqttConfig.topicControl, cmd, qos: MqttQos.atMostOnce);
    _syncHeartbeat();
    notifyListeners();
  }

  void releaseDriveCommand() {
    _activeMotorCmd = null;
    _activeDriveCommand = 'STANDBY';
    _syncHeartbeat();
    // QoS 1 agar perintah STOP tidak pernah hilang di jaringan
    publish(MqttConfig.topicControl, MqttConfig.cmdStop, qos: MqttQos.atLeastOnce);
    notifyListeners();
  }

  // Emergency Stop (menghentikan motor + servo sekaligus di ESP32)
  void emergencyStop({String reason = 'EMERGENCY STOP TRIGGERED!'}) {
    _clearAllActiveControls();
    _activeDriveCommand = 'EMERGENCY_STOP';
    _gripperStatus = 'HOLD';
    publish(
      MqttConfig.topicControl,
      MqttConfig.cmdEmergencyStop,
      qos: MqttQos.atLeastOnce,
    );
    _addLog('SAFETY > $reason', LogType.error);
    notifyListeners();
  }

  // Servo Actuator Tap Controls (sinkron dengan robot_v2: 4 deg per tap)
  void startGripperCommand(String action) {
    if (_activeServoCmd == action) return;
    _activeServoCmd = action;
    if (action == MqttConfig.cmdCapitNaik) {
      _armAngle = max(10, _armAngle - 4);
      _gripperStatus = 'NAIK';
    } else if (action == MqttConfig.cmdCapitTurun) {
      _armAngle = min(180, _armAngle + 4);
      _gripperStatus = 'TURUN';
    } else if (action == MqttConfig.cmdCapitBuka) {
      _gripAngle = min(180, _gripAngle + 4);
      _gripperStatus = 'BUKA';
    } else if (action == MqttConfig.cmdCapitTutup) {
      _gripAngle = max(40, _gripAngle - 4);
      _gripperStatus = 'JEPIT';
    }
    publish(MqttConfig.topicControl, action, qos: MqttQos.atMostOnce);
    notifyListeners();
  }

  void releaseGripperCommand() {
    if (_activeServoCmd == null) return;
    _activeServoCmd = null;
    _gripperStatus = 'HOLD';
    notifyListeners();
  }

  void sendWifiReset() {
    publish(
      MqttConfig.topicControl,
      'WIFI_RESET',
      qos: MqttQos.atLeastOnce,
    );
    _addLog('SYS > WIFI_RESET dikirim (Buka AP IRIS-ROVER-AP)', LogType.info);
  }

  void setTempDangerLimit(double limit) {
    final clamped = limit.clamp(25.0, 100.0).toDouble();
    _tempDangerLimit = clamped;
    publish(
      MqttConfig.topicControl,
      'TEMP_LIMIT:${clamped.toStringAsFixed(1)}',
      qos: MqttQos.atLeastOnce,
    );
    _addLog(
      'CFG > Batas suhu Hotspot diubah ke ${clamped.toStringAsFixed(1)}°C',
      LogType.info,
    );
    notifyListeners();
  }

  // Speed PWM Slider (QoS 1 + retain agar sinkron saat ESP32 reconnect)
  void setSpeed(int speed) {
    final clamped = speed.clamp(0, 255);
    _currentSpeed = clamped;
    publish(
      MqttConfig.topicSpeed,
      clamped.toString(),
      qos: MqttQos.atLeastOnce,
      retain: true,
    );
    notifyListeners();
  }

  // GARUDA Operation: Trigger ESP32 untuk HTTP PATCH ke Firebase MCC
  void sendMissionCheckpoint(String checkpoint) {
    _lastMccStatus = 'SENDING $checkpoint...';
    publish(
      MqttConfig.topicMission,
      checkpoint,
      qos: MqttQos.atLeastOnce,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    _espWatchdogTimer?.cancel();
    _heartbeatTimer?.cancel();
    _updatesSub?.cancel();
    if (_client != null) {
      _client!.onDisconnected = null;
      _client!.onConnected = null;
      _client!.onAutoReconnect = null;
      _client!.onAutoReconnected = null;
      _client!.disconnect();
    }
    super.dispose();
  }
}

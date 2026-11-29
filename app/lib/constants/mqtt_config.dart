import 'mqtt_secrets.dart';

/// MQTT Configuration and Topics Definition
/// Disinkronkan 100% dengan Firmware ESP32 `robot.ino`
class MqttConfig {
  MqttConfig._();

  // EMQX Cloud Connection (WSS Port 8084 <-> ESP32 MQTTS Port 8883)
  static const String broker = String.fromEnvironment(
    'MQTT_BROKER',
    defaultValue: MqttSecrets.broker,
  );
  static const int port = int.fromEnvironment(
    'MQTT_PORT',
    defaultValue: MqttSecrets.port,
  );
  static const String username = String.fromEnvironment(
    'MQTT_USER',
    defaultValue: MqttSecrets.username,
  );
  static const String password = String.fromEnvironment(
    'MQTT_PASS',
    defaultValue: MqttSecrets.password,
  );
  static const bool useWss = true;
  static const String websocketPath = '/mqtt';

  // Publish Topics (Flutter -> ESP32)
  static const String topicControl = 'garuda/iot_iris_ab5c9/kendali';
  static const String topicSpeed = 'garuda/iot_iris_ab5c9/kendali/speed';
  static const String topicPing = 'garuda/iot_iris_ab5c9/ping';
  static const String topicMission = 'garuda/iot_iris_ab5c9/misi';

  // Subscribe Topics (ESP32 -> Flutter)
  static const String topicTelemetry = 'garuda/iot_iris_ab5c9/sensor/suhu';
  static const String topicDiag = 'garuda/iot_iris_ab5c9/status/diag';
  static const String topicStatus = 'garuda/iot_iris_ab5c9/status/online';
  static const String topicPong = 'garuda/iot_iris_ab5c9/pong';
  static const String topicMissionStatus = 'garuda/iot_iris_ab5c9/misi/status';

  // Drive Commands
  static const String cmdMaju = 'MAJU';
  static const String cmdMundur = 'MUNDUR';
  static const String cmdKiri = 'KIRI';
  static const String cmdKanan = 'KANAN';
  static const String cmdStop = 'STOP';
  static const String cmdEmergencyStop = 'EMERGENCY_STOP';

  // Servo Actuator Commands (Hold-to-move + CAPIT_STOP on release)
  static const String cmdCapitNaik = 'CAPIT_NAIK';
  static const String cmdCapitTurun = 'CAPIT_TURUN';
  static const String cmdCapitBuka = 'CAPIT_BUKA';
  static const String cmdCapitTutup = 'CAPIT_TUTUP';
  static const String cmdCapitStop = 'CAPIT_STOP';

  // GARUDA Operation Firebase MCC Checkpoint Triggers (via ESP32)
  static const String missionHotspot = 'HOTSPOT';
  static const String missionVictim = 'VICTIM';
  static const String missionRescue = 'RESCUE';
  static const String missionReset = 'RESET';

  // Default ESP32-CAM Local Stream URL (terpisah dari MQTT robot)
  static const String defaultCameraUrl = 'http://192.168.4.1:81/stream';
}

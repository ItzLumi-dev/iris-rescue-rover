import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';
import '../constants/mqtt_config.dart';
import '../services/mqtt_service.dart';
import 'mjpeg_stream_view.dart';

enum HubViewMode { camera, terminal }

class TerminalCard extends StatefulWidget {
  const TerminalCard({super.key});

  @override
  State<TerminalCard> createState() => _TerminalCardState();
}

class _TerminalCardState extends State<TerminalCard> {
  final ScrollController _scrollController = ScrollController();
  int _lastLogCount = 0;

  // Default langsung menampilkan ESP32-CAM Live Video untuk operasi No-LOS GARUDA
  HubViewMode _viewMode = HubViewMode.camera;
  bool _streamEnabled = true;
  bool _flashOn = false;
  String _camRes = 'vga';
  double _camFps = 0.0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _toggleFlash(String streamUrl) async {
    final nextState = !_flashOn;
    setState(() => _flashOn = nextState);
    await sendCamControlGet(streamUrl, '/flash?state=${nextState ? 1 : 0}');
  }

  Future<void> _cycleResolution(String streamUrl) async {
    final next = _camRes == 'qvga'
        ? 'vga'
        : (_camRes == 'vga' ? 'svga' : 'qvga');
    setState(() => _camRes = next);
    await sendCamControlGet(streamUrl, '/res?mode=$next');
  }

  Future<void> _showCameraUrlDialog(BuildContext context, MqttService mqtt) async {
    final controller = TextEditingController(text: mqtt.cameraStreamUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('URL Stream ESP32-CAM'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'MJPEG URL (Port 81)',
                hintText: 'http://192.168.4.1:81/stream',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Backup AP ESP32-CAM: http://192.168.4.1:81/stream\n'
              'Saat terhubung Wi-Fi STA, IP terisi otomatis via MQTT.',
              style: AppStyles.labelSm(color: AppColors.onSurfaceVariant),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              controller.text = MqttConfig.defaultCameraUrl;
            },
            child: const Text('AP DEFAULT'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('BATAL'),
          ),
          FilledButton(
            onPressed: () {
              mqtt.setCameraStreamUrl(controller.text);
              Navigator.pop(ctx);
            },
            child: const Text('SIMPAN'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mqttService = context.watch<MqttService>();
    final logs = mqttService.terminalLogs;

    if (_viewMode == HubViewMode.terminal &&
        (logs.length != _lastLogCount || logs.length == 18)) {
      _lastLogCount = logs.length;
      _scrollToBottom();
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppStyles.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Bar with LIVE CAM <-> TERMINAL Tab Switcher
          Row(
            children: [
              // Mode Switcher Pill
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(9999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTabBtn(
                      label: 'ESP32-CAM',
                      icon: Icons.videocam_rounded,
                      selected: _viewMode == HubViewMode.camera,
                      onTap: () => setState(() => _viewMode = HubViewMode.camera),
                    ),
                    _buildTabBtn(
                      label: 'TERMINAL',
                      icon: Icons.terminal_rounded,
                      selected: _viewMode == HubViewMode.terminal,
                      onTap: () => setState(() => _viewMode = HubViewMode.terminal),
                    ),
                  ],
                ),
              ),
              const Spacer(),

              if (_viewMode == HubViewMode.camera) ...[
                // FPS Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainer,
                    borderRadius: BorderRadius.circular(9999),
                  ),
                  child: Text(
                    '${_camFps.toStringAsFixed(1)} FPS • ${_camRes.toUpperCase()}',
                    style: AppStyles.labelSm(
                      color: _camFps > 0 ? AppColors.secondary : AppColors.onSurfaceVariant,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // Resolution cycle button
                _buildSmallIconAction(
                  icon: Icons.hd_rounded,
                  tooltip: 'Ganti Resolusi (QVGA/VGA/SVGA)',
                  active: false,
                  onTap: () => _cycleResolution(mqttService.cameraStreamUrl),
                ),
                const SizedBox(width: 4),
                // Flash LED Toggle
                _buildSmallIconAction(
                  icon: _flashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                  tooltip: 'Flash LED ESP32-CAM',
                  active: _flashOn,
                  onTap: () => _toggleFlash(mqttService.cameraStreamUrl),
                ),
                const SizedBox(width: 4),
                // Play/Pause Stream
                _buildSmallIconAction(
                  icon: _streamEnabled ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  tooltip: _streamEnabled ? 'Pause Video' : 'Start Video',
                  active: _streamEnabled,
                  onTap: () => setState(() => _streamEnabled = !_streamEnabled),
                ),
                const SizedBox(width: 4),
                // Edit Camera IP/URL
                _buildSmallIconAction(
                  icon: Icons.settings_ethernet_rounded,
                  tooltip: 'Atur URL ESP32-CAM',
                  active: false,
                  onTap: () => _showCameraUrlDialog(context, mqttService),
                ),
              ] else ...[
                // Dynamic SD Log Pill
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainer,
                    borderRadius: BorderRadius.circular(9999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: mqttService.stSd
                              ? AppColors.tertiary
                              : AppColors.onSurfaceVariant,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        mqttService.sdLogFile,
                        style: AppStyles.labelSm(
                          color: AppColors.tertiary,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => mqttService.clearTerminal(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'CLEAR',
                      style: AppStyles.labelSm(
                        color: AppColors.onSurfaceVariant,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 8),

          // Main Viewport (Live ESP32-CAM Video OR Dark MQTT Terminal)
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.inverseSurface,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x55000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: _viewMode == HubViewMode.camera
                    ? MjpegStreamView(
                        streamUrl: mqttService.cameraStreamUrl,
                        isRunning: _streamEnabled,
                        onFpsChanged: (fps) {
                          if (mounted) setState(() => _camFps = fps);
                        },
                      )
                    : _buildTerminalViewport(logs),
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Mini Telemetry Strip
          Row(
            children: [
              _buildMiniTelemetryItem(
                label: 'MCC FIREBASE:',
                value: mqttService.lastMccStatus,
                valueColor: mqttService.lastMccStatus.contains('OK')
                    ? AppColors.secondary
                    : (mqttService.lastMccStatus.contains('FAIL') ||
                            mqttService.lastMccStatus.contains('ERR')
                        ? AppColors.tertiary
                        : AppColors.primary),
              ),
              const SizedBox(width: 8),
              _buildMiniTelemetryItem(
                label: 'PING (RTT):',
                value: mqttService.pingMs > 0 ? '${mqttService.pingMs} ms' : '-- ms',
                valueColor: AppColors.primary,
              ),
              const SizedBox(width: 8),
              _buildMiniTelemetryItem(
                label: 'RTC DS3231:',
                value: mqttService.rtcTime,
                valueColor: AppColors.onSurface,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTerminalViewport(List logs) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'BROKER: ${MqttConfig.broker}:${MqttConfig.port} (WSS)',
                  style: AppStyles.labelSm(
                    color: AppColors.inverseOnSurface.withOpacity(0.65),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'BUFFER: ${logs.length}/18',
                style: AppStyles.labelSm(
                  color: AppColors.inverseOnSurface.withOpacity(0.65),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Divider(
            height: 1,
            thickness: 1,
            color: AppColors.inverseOnSurface.withOpacity(0.14),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: EdgeInsets.zero,
              itemCount: logs.length,
              physics: const ClampingScrollPhysics(),
              itemBuilder: (context, index) {
                final item = logs[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1.2),
                  child: Text(
                    '${item.timestamp} ${item.message}',
                    style: AppStyles.labelSm(
                      color: item.color,
                      weight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBtn({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? AppColors.surfaceContainerLowest : Colors.transparent,
          borderRadius: BorderRadius.circular(9999),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x0F0F172A),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? AppColors.primary : AppColors.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppStyles.labelSm(
                color: selected ? AppColors.primary : AppColors.onSurfaceVariant,
                weight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmallIconAction({
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: active ? AppColors.primary : AppColors.surfaceContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 15,
            color: active ? AppColors.onPrimary : AppColors.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildMiniTelemetryItem({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppStyles.labelSm(color: AppColors.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: AppStyles.labelMd(
                  color: valueColor,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

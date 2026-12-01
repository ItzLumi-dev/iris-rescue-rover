import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';
import '../services/mqtt_service.dart';

class HeaderBar extends StatelessWidget {
  const HeaderBar({super.key});

  @override
  Widget build(BuildContext context) {
    final mqttService = context.watch<MqttService>();

    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surface.withOpacity(0.95),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Left Status Clusters
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // MQTT Broker Status Pill (Tap to manually reconnect)
                  GestureDetector(
                    onTap: () {
                      if (mqttService.connectionStatus != MqttStatus.connected &&
                          mqttService.connectionStatus != MqttStatus.connecting) {
                        mqttService.connect();
                      }
                    },
                    child: _buildMqttStatusPill(mqttService.connectionStatus),
                  ),
                  const SizedBox(width: 8),

                  // ESP32 LWT Status Pill
                  _buildEspStatusPill(mqttService.isEspOnline),
                  const SizedBox(width: 8),

                  // Real RSSI & RTT Ping Pill
                  _buildNetworkPill(mqttService.wifiRssi, mqttService.pingMs),
                  const SizedBox(width: 8),

                  // Live 4-Module Hardware Health Pill (MLX, RTC, SD, OLED)
                  _buildHardwareHealthPill(mqttService),
                  const SizedBox(width: 8),

                  // Dynamic MicroSD Log File Pill
                  _buildSdRecordPill(mqttService.sdLogFile, mqttService.stSd),
                ],
              ),
            ),
          ),

          const SizedBox(width: 14),

          // Right Action Cluster
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildWifiResetButton(context, mqttService),
              const SizedBox(width: 8),
              // E-STOP Button (sends EMERGENCY_STOP to stop motor + servo)
              _buildEmergencyStopButton(context, mqttService),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pillShell({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(9999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildMqttStatusPill(MqttStatus status) {
    Color dotColor;
    String text;
    Color textColor;

    switch (status) {
      case MqttStatus.connected:
        dotColor = AppColors.secondaryFixedDim;
        text = 'ONLINE';
        textColor = AppColors.secondary;
        break;
      case MqttStatus.connecting:
        dotColor = Colors.orangeAccent;
        text = 'SYNC...';
        textColor = Colors.orange.shade800;
        break;
      case MqttStatus.disconnected:
      case MqttStatus.error:
        dotColor = AppColors.error;
        text = 'OFFLINE';
        textColor = AppColors.error;
        break;
    }

    return _pillShell(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            'MQTT',
            style: AppStyles.labelMd(
              color: AppColors.onSurface,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            text,
            style: AppStyles.labelMd(color: textColor, weight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _buildEspStatusPill(bool isOnline) {
    return _pillShell(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.memory_rounded,
            size: 14,
            color: isOnline ? AppColors.secondary : AppColors.error,
          ),
          const SizedBox(width: 5),
          Text(
            'BOT:',
            style: AppStyles.labelMd(color: AppColors.onSurfaceVariant),
          ),
          const SizedBox(width: 4),
          Text(
            isOnline ? 'READY' : 'OFFLINE',
            style: AppStyles.labelMd(
              color: isOnline ? AppColors.secondary : AppColors.error,
              weight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNetworkPill(int rssi, int pingMs) {
    final rssiText = rssi != 0 ? '$rssi dBm' : '-- dBm';
    final pingText = pingMs > 0 ? '$pingMs ms' : '-- ms';
    final rssiColor = rssi == 0
        ? AppColors.onSurfaceVariant
        : (rssi >= -70
            ? AppColors.secondary
            : (rssi >= -80 ? Colors.orange.shade800 : AppColors.tertiary));
    final pingColor = pingMs == 0
        ? AppColors.onSurfaceVariant
        : (pingMs < 150
            ? AppColors.primary
            : (pingMs < 300 ? Colors.orange.shade800 : AppColors.tertiary));

    return _pillShell(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi, size: 14, color: rssiColor),
          const SizedBox(width: 5),
          Text(
            rssiText,
            style: AppStyles.labelMd(color: rssiColor, weight: FontWeight.w700),
          ),
          const SizedBox(width: 6),
          Text(
            '|',
            style: AppStyles.labelMd(color: AppColors.chassisBorder),
          ),
          const SizedBox(width: 6),
          Text(
            'RTT $pingText',
            style: AppStyles.labelMd(color: pingColor, weight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _buildHardwareHealthPill(MqttService mqtt) {
    Widget badge(String name, bool ok) {
      final color = !mqtt.isEspOnline
          ? AppColors.onSurfaceVariant
          : (ok ? AppColors.secondary : AppColors.tertiary);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Text(
          name,
          style: AppStyles.labelSm(color: color, weight: FontWeight.w700),
        ),
      );
    }

    return _pillShell(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.health_and_safety_rounded,
            size: 14,
            color: mqtt.hasComponentError
                ? AppColors.tertiary
                : AppColors.secondary,
          ),
          const SizedBox(width: 4),
          badge('MLX', mqtt.stMlx),
          badge('RTC', mqtt.stRtc),
          badge('SD', mqtt.stSd),
          badge('OLED', mqtt.stOled),
        ],
      ),
    );
  }

  Widget _buildSdRecordPill(String fileName, bool sdOk) {
    return _pillShell(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: sdOk ? AppColors.tertiary : AppColors.onSurfaceVariant,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            fileName,
            style: AppStyles.labelMd(color: AppColors.onSurfaceVariant),
          ),
          const SizedBox(width: 4),
          Text(
            sdOk ? '[REC]' : '[OFF]',
            style: AppStyles.labelMd(
              color: sdOk ? AppColors.tertiary : AppColors.onSurfaceVariant,
              weight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWifiResetButton(BuildContext context, MqttService mqttService) {
    return GestureDetector(
      onTap: () async {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Ganti WiFi Robot?'),
            content: const Text(
              'ESP32 akan berhenti, menghapus hotspot tersimpan, dan membuka portal AP "IRIS-ROVER-AP" (192.168.4.1).',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('BATAL'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('RESET WIFI'),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          mqttService.sendWifiReset();
        }
      },
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(9999),
          border: Border.all(color: AppColors.primary.withOpacity(0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_find_rounded, color: AppColors.primary, size: 16),
            const SizedBox(width: 5),
            Text(
              'GANTI WIFI',
              style: AppStyles.labelSm(
                color: AppColors.primary,
                weight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmergencyStopButton(BuildContext context, MqttService mqttService) {
    return GestureDetector(
      onTap: () {
        mqttService.emergencyStop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('EMERGENCY_STOP DIKIRIM KE ROBOT (MOTOR & SERVO STOP)!'),
            backgroundColor: AppColors.tertiary,
            duration: Duration(seconds: 1),
          ),
        );
      },
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: AppColors.tertiaryContainer,
          borderRadius: BorderRadius.circular(9999),
          boxShadow: const [
            BoxShadow(
              color: Color(0xFF930015),
              offset: Offset(0, 3),
              blurRadius: 0,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.onTertiaryContainer,
              size: 18,
            ),
            const SizedBox(width: 6),
            Text(
              'E-STOP',
              style: AppStyles.labelLg(
                color: AppColors.onTertiaryContainer,
                weight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

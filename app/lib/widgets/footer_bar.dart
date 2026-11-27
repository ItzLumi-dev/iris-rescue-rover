import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';
import '../services/mqtt_service.dart';

class FooterBar extends StatelessWidget {
  const FooterBar({super.key});

  @override
  Widget build(BuildContext context) {
    final mqttService = context.watch<MqttService>();
    final isConnected = mqttService.connectionStatus == MqttStatus.connected;
    final isBotReady = isConnected && mqttService.isEspOnline;

    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest.withOpacity(0.95),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 6,
            offset: const Offset(0, -1),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Left Info
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'GARUDA OPERATION:',
                style: AppStyles.labelSm(color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(width: 5),
              Text(
                'IRIS ROBOT',
                style: AppStyles.labelSm(
                  color: AppColors.primary,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 16),
              Text(
                'WATCHDOG 700ms / HB 250ms',
                style: AppStyles.labelSm(color: AppColors.onSurfaceVariant),
              ),
            ],
          ),

          // Right Info
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'OBJ / AMB:',
                style: AppStyles.labelSm(color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(width: 5),
              Text(
                mqttService.isEspOnline
                    ? '${mqttService.temperature.toStringAsFixed(1)}°C / ${mqttService.ambientTemperature.toStringAsFixed(1)}°C'
                    : '--.-°C / --.-°C',
                style: AppStyles.labelSm(
                  color: mqttService.tempStatus == TempStatus.bahaya
                      ? AppColors.tertiary
                      : AppColors.onSurface,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 16),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isBotReady
                      ? AppColors.secondaryFixedDim
                      : (isConnected ? Colors.orangeAccent : AppColors.error),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                isBotReady
                    ? 'ESP32 SYNC OK'
                    : (isConnected ? 'WAITING ESP32' : 'OFFLINE'),
                style: AppStyles.labelSm(
                  color: isBotReady
                      ? AppColors.secondary
                      : (isConnected ? Colors.orange.shade800 : AppColors.error),
                  weight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

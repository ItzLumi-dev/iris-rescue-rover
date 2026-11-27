import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';
import '../constants/mqtt_config.dart';
import '../services/mqtt_service.dart';

class TemperatureCard extends StatelessWidget {
  const TemperatureCard({super.key});

  @override
  Widget build(BuildContext context) {
    final mqttService = context.watch<MqttService>();
    final temp = mqttService.temperature;
    final amb = mqttService.ambientTemperature;
    final status = mqttService.tempStatus;

    Color badgeBg;
    Color badgeText;
    Color sparklineColor;

    switch (status) {
      case TempStatus.normal:
        badgeBg = AppColors.surfaceContainer;
        badgeText = AppColors.secondary;
        sparklineColor = AppColors.primary;
        break;
      case TempStatus.hangat:
        badgeBg = const Color(0xFFFFECC8);
        badgeText = const Color(0xFFB45309);
        sparklineColor = const Color(0xFFD97706);
        break;
      case TempStatus.bahaya:
        badgeBg = AppColors.tertiary;
        badgeText = AppColors.onTertiary;
        sparklineColor = AppColors.tertiary;
        break;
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
          // Header Row
          Row(
            children: [
              const Icon(
                Icons.device_thermostat_rounded,
                color: AppColors.primary,
                size: 18,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'MLX90614 IR SENSOR',
                    style: AppStyles.labelMd(
                      color: AppColors.onSurface,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(9999),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      mqttService.isEspOnline
                          ? mqttService.tempStatusLabel
                          : 'OFFLINE',
                      style: AppStyles.labelSm(
                        color: badgeText,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 4),

          // Big Object Temperature Readout & Ambient + Threshold
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        mqttService.isEspOnline
                            ? temp.toStringAsFixed(1)
                            : '--.-',
                        style: AppStyles.headlineXl(
                          color: status == TempStatus.bahaya
                              ? AppColors.tertiary
                              : AppColors.onSurface,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '°C',
                        style: AppStyles.headlineMd(
                          color: status == TempStatus.bahaya
                              ? AppColors.tertiary
                              : AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'AMB: ${mqttService.isEspOnline ? '${amb.toStringAsFixed(1)}°C' : '--°C'}',
                        style: AppStyles.labelSm(
                          color: AppColors.onSurfaceVariant,
                          weight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Hotspot ≥ 40°C',
                        style: AppStyles.labelSm(
                          color: AppColors.tertiary,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 4),

          // Dynamic Sparkline Graph
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: CustomPaint(
                size: Size.infinite,
                painter: SparklinePainter(
                  data: mqttService.tempHistory.isEmpty
                      ? const [28.0, 28.0]
                      : mqttService.tempHistory,
                  lineColor: sparklineColor,
                ),
              ),
            ),
          ),

          const SizedBox(height: 6),

          // GARUDA MCC Checkpoint Triggers (ESP32 -> Firebase RTDB PATCH)
          Row(
            children: [
              _buildMccButton(
                label: 'HOTSPOT',
                isDone: mqttService.mccHotspotSent,
                activeColor: AppColors.tertiary,
                onTap: () =>
                    mqttService.sendMissionCheckpoint(MqttConfig.missionHotspot),
              ),
              const SizedBox(width: 5),
              _buildMccButton(
                label: 'VICTIM',
                isDone: mqttService.mccVictimSent,
                activeColor: AppColors.primary,
                onTap: () =>
                    mqttService.sendMissionCheckpoint(MqttConfig.missionVictim),
              ),
              const SizedBox(width: 5),
              _buildMccButton(
                label: 'RESCUE',
                isDone: mqttService.mccRescueSent,
                activeColor: AppColors.secondary,
                onTap: () =>
                    mqttService.sendMissionCheckpoint(MqttConfig.missionRescue),
              ),
              const SizedBox(width: 5),
              GestureDetector(
                onTap: () =>
                    mqttService.sendMissionCheckpoint(MqttConfig.missionReset),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.refresh_rounded,
                    size: 14,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMccButton({
    required String label,
    required bool isDone,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          decoration: BoxDecoration(
            color: isDone ? activeColor : AppColors.surfaceContainer,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDone ? activeColor : activeColor.withOpacity(0.35),
              width: 1.2,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isDone ? Icons.check_circle_rounded : Icons.send_rounded,
                  size: 12,
                  color: isDone ? Colors.white : activeColor,
                ),
                const SizedBox(width: 3),
                Text(
                  label,
                  style: AppStyles.labelSm(
                    color: isDone ? Colors.white : AppColors.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SparklinePainter extends CustomPainter {
  final List<double> data;
  final Color lineColor;

  SparklinePainter({required this.data, required this.lineColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty || size.width <= 0 || size.height <= 0) return;

    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withOpacity(0.20),
          lineColor.withOpacity(0.01),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.fill;

    double minVal = data.reduce((a, b) => a < b ? a : b);
    double maxVal = data.reduce((a, b) => a > b ? a : b);

    minVal = minVal - 2.0;
    maxVal = maxVal + 2.0;
    if (maxVal <= minVal) maxVal = minVal + 5.0;

    final path = Path();
    final fillPath = Path();

    final dx = size.width / (data.length - 1 <= 0 ? 1 : data.length - 1);

    for (int i = 0; i < data.length; i++) {
      final x = i * dx;
      final normalized = (data[i] - minVal) / (maxVal - minVal);
      final y = size.height - (normalized * size.height).clamp(0.0, size.height);

      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        final prevX = (i - 1) * dx;
        final prevNorm = (data[i - 1] - minVal) / (maxVal - minVal);
        final prevY = size.height - (prevNorm * size.height).clamp(0.0, size.height);

        final controlX1 = prevX + dx / 2;
        final controlY1 = prevY;
        final controlX2 = prevX + dx / 2;
        final controlY2 = y;

        path.cubicTo(controlX1, controlY1, controlX2, controlY2, x, y);
        fillPath.cubicTo(controlX1, controlY1, controlX2, controlY2, x, y);
      }
    }

    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant SparklinePainter oldDelegate) {
    return oldDelegate.data != data || oldDelegate.lineColor != lineColor;
  }
}

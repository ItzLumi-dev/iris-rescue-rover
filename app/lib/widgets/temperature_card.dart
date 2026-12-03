import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';
import '../services/mqtt_service.dart';

class TemperatureCard extends StatelessWidget {
  const TemperatureCard({super.key});

  Future<void> _showLimitDialog(
    BuildContext context,
    MqttService mqttService,
  ) async {
    final controller = TextEditingController(
      text: mqttService.tempDangerLimit.toStringAsFixed(1),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        titlePadding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        title: const Text(
          'Atur Batas Suhu Hotspot',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'Batas Hotspot (°C)',
            helperText: 'Rentang 25.0 – 100.0 °C',
            suffixText: '°C',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('BATAL'),
          ),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(
                controller.text.trim().replaceAll(',', '.'),
              );
              if (val != null && val >= 25.0 && val <= 100.0) {
                Navigator.of(ctx).pop(val);
              }
            },
            child: const Text('SIMPAN'),
          ),
        ],
      ),
    );
    if (result != null) {
      mqttService.setTempDangerLimit(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mqttService = context.watch<MqttService>();
    final temp = mqttService.temperature;
    final dangerLimit = mqttService.tempDangerLimit;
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
                      GestureDetector(
                        onTap: () => _showLimitDialog(context, mqttService),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.tertiaryFixed,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Hotspot ≥ ${dangerLimit.toStringAsFixed(1)}°C',
                                style: AppStyles.labelSm(
                                  color: AppColors.tertiary,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.tune_rounded,
                                size: 12,
                                color: AppColors.tertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 4),

          // Dynamic Sparkline Graph with 3 Dashed Threshold Lines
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
                  dangerLimit: dangerLimit,
                ),
              ),
            ),
          ),

          const SizedBox(height: 6),

          // Auto Firebase Hotspot Status Strip (mirrors robot_v2)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: mqttService.fbHotspotSent
                  ? AppColors.tertiaryFixed
                  : AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'FIREBASE AUTO-ALERT:',
                  style: AppStyles.labelSm(
                    color: AppColors.onSurfaceVariant,
                    weight: FontWeight.w700,
                  ),
                ),
                Text(
                  mqttService.fbHotspotSent
                      ? 'TRIGGERED (≥ ${dangerLimit.toStringAsFixed(1)}°C)'
                      : 'STANDBY',
                  style: AppStyles.labelSm(
                    color: mqttService.fbHotspotSent
                        ? AppColors.tertiary
                        : AppColors.secondary,
                    weight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SparklinePainter extends CustomPainter {
  final List<double> data;
  final Color lineColor;
  final double dangerLimit;

  SparklinePainter({
    required this.data,
    required this.lineColor,
    required this.dangerLimit,
  });

  void _drawDashedThreshold(
    Canvas canvas,
    Size size,
    double tempVal,
    double minVal,
    double maxVal,
    Color color,
    String label,
  ) {
    final normalized = (tempVal - minVal) / (maxVal - minVal);
    final y = size.height - (normalized * size.height).clamp(0.0, size.height);
    final dashPaint = Paint()
      ..color = color.withOpacity(0.55)
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;

    const double dashWidth = 4.0;
    const double dashSpace = 4.0;
    double x = 0.0;
    while (x < size.width - 26) {
      canvas.drawLine(Offset(x, y), Offset(x + dashWidth, y), dashPaint);
      x += dashWidth + dashSpace;
    }

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: color.withOpacity(0.85),
          fontSize: 8.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width, (y - tp.height / 2).clamp(0.0, size.height - tp.height)));
  }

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

    if (minVal > 26.0) minVal = 26.0;
    if (maxVal < dangerLimit + 3.0) maxVal = dangerLimit + 3.0;
    minVal = minVal - 1.5;
    maxVal = maxVal + 1.5;
    if (maxVal <= minVal) maxVal = minVal + 5.0;

    // 3 Garis Batas Suhu Putus-Putus: Normal (30°C), Waspada (35°C), Hotspot (dinamis)
    _drawDashedThreshold(canvas, size, 30.0, minVal, maxVal, AppColors.secondary, '30°');
    _drawDashedThreshold(canvas, size, 35.0, minVal, maxVal, const Color(0xFFD97706), '35°');
    _drawDashedThreshold(
      canvas,
      size,
      dangerLimit,
      minVal,
      maxVal,
      AppColors.tertiary,
      '${dangerLimit.toStringAsFixed(0)}°',
    );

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
    return oldDelegate.data != data ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.dangerLimit != dangerLimit;
  }
}

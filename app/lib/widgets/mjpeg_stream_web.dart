import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';

class MjpegStreamPlatformView extends StatelessWidget {
  final String streamUrl;
  final bool isRunning;
  final ValueChanged<double>? onFpsChanged;
  final ValueChanged<String>? onStatusChanged;

  const MjpegStreamPlatformView({
    super.key,
    required this.streamUrl,
    required this.isRunning,
    this.onFpsChanged,
    this.onStatusChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (!isRunning) {
      return Center(
        child: Text(
          'STREAM PAUSED',
          style: AppStyles.labelMd(color: AppColors.inverseOnSurface),
        ),
      );
    }

    return Image.network(
      streamUrl,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_rounded,
                color: AppColors.tertiary, size: 28),
            const SizedBox(height: 6),
            Text(
              'ESP32-CAM OFFLINE',
              style: AppStyles.labelMd(
                color: AppColors.tertiary,
                weight: FontWeight.w700,
              ),
            ),
            Text(
              streamUrl,
              style: AppStyles.labelSm(
                color: AppColors.inverseOnSurface.withOpacity(0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> sendCamControlGetImpl(String streamUrl, String pathAndQuery) async {
  return false;
}

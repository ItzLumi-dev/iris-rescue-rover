import 'package:flutter/material.dart';

import 'mjpeg_stream_io.dart'
    if (dart.library.html) 'mjpeg_stream_web.dart'
    if (dart.library.js_interop) 'mjpeg_stream_web.dart' as impl;

/// Platform-aware ESP32-CAM MJPEG live video stream widget.
/// - Android/iOS/Desktop: Native HTTP multipart JPEG parser (gaplessPlayback)
/// - Web: Direct image stream preview
class MjpegStreamView extends StatelessWidget {
  final String streamUrl;
  final bool isRunning;
  final ValueChanged<double>? onFpsChanged;
  final ValueChanged<String>? onStatusChanged;

  const MjpegStreamView({
    super.key,
    required this.streamUrl,
    this.isRunning = true,
    this.onFpsChanged,
    this.onStatusChanged,
  });

  @override
  Widget build(BuildContext context) {
    return impl.MjpegStreamPlatformView(
      streamUrl: streamUrl,
      isRunning: isRunning,
      onFpsChanged: onFpsChanged,
      onStatusChanged: onStatusChanged,
    );
  }
}

/// Sends a lightweight HTTP GET command to ESP32-CAM Port 80 (e.g. /flash, /res)
Future<bool> sendCamControlGet(String streamUrl, String pathAndQuery) {
  return impl.sendCamControlGetImpl(streamUrl, pathAndQuery);
}

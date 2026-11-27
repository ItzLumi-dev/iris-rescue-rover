import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';

class MjpegStreamPlatformView extends StatefulWidget {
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
  State<MjpegStreamPlatformView> createState() => _MjpegStreamPlatformViewState();
}

class _MjpegStreamPlatformViewState extends State<MjpegStreamPlatformView> {
  HttpClient? _httpClient;
  StreamSubscription<List<int>>? _subscription;
  Timer? _retryTimer;

  Uint8List? _currentFrame;
  String _statusText = 'CONNECTING';
  bool _hasError = false;
  int _framesInWindow = 0;
  DateTime _fpsWindowStart = DateTime.now();

  @override
  void initState() {
    super.initState();
    if (widget.isRunning) {
      _startStream();
    }
  }

  @override
  void didUpdateWidget(covariant MjpegStreamPlatformView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl ||
        oldWidget.isRunning != widget.isRunning) {
      _stopStream();
      if (widget.isRunning) {
        _startStream();
      }
    }
  }

  void _updateStatus(String status, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusText = status;
      _hasError = isError;
    });
    widget.onStatusChanged?.call(status);
  }

  void _stopStream() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _subscription?.cancel();
    _subscription = null;
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  Future<void> _startStream() async {
    _stopStream();
    final uri = Uri.tryParse(widget.streamUrl);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      _updateStatus('URL KAMERA TIDAK VALID', isError: true);
      return;
    }

    _updateStatus('CONNECTING...');
    _framesInWindow = 0;
    _fpsWindowStart = DateTime.now();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    _httpClient = client;

    try {
      final request = await client.getUrl(uri);
      final response = await request.close();

      if (response.statusCode != 200) {
        _updateStatus('HTTP ${response.statusCode}', isError: true);
        _scheduleRetry();
        return;
      }

      _updateStatus('LIVE');

      // JPEG SOI (0xFF 0xD8) ... EOI (0xFF 0xD9) streaming parser
      final List<int> buffer = <int>[];
      bool inFrame = false;

      _subscription = response.listen(
        (chunk) {
          for (int i = 0; i < chunk.length; i++) {
            final b = chunk[i];
            if (!inFrame) {
              if (buffer.isNotEmpty && buffer.last == 0xFF && b == 0xD8) {
                buffer
                  ..clear()
                  ..add(0xFF)
                  ..add(0xD8);
                inFrame = true;
              } else {
                buffer
                  ..clear()
                  ..add(b);
              }
            } else {
              buffer.add(b);
              if (buffer.length >= 2 &&
                  buffer[buffer.length - 2] == 0xFF &&
                  b == 0xD9) {
                final frameBytes = Uint8List.fromList(buffer);
                buffer.clear();
                inFrame = false;
                _onFrameDecoded(frameBytes);
              } else if (buffer.length > 350000) {
                // Guard against malformed frame eating RAM
                buffer.clear();
                inFrame = false;
              }
            }
          }
        },
        onError: (_) {
          _updateStatus('STREAM TERPUTUS', isError: true);
          _scheduleRetry();
        },
        onDone: () {
          _updateStatus('STREAM SELESAI', isError: true);
          _scheduleRetry();
        },
        cancelOnError: true,
      );
    } catch (_) {
      _updateStatus('OFFLINE (${uri.host})', isError: true);
      _scheduleRetry();
    }
  }

  void _onFrameDecoded(Uint8List frameBytes) {
    if (!mounted) return;
    _framesInWindow++;
    final now = DateTime.now();
    final elapsedMs = now.difference(_fpsWindowStart).inMilliseconds;
    if (elapsedMs >= 1000) {
      final fps = (_framesInWindow * 1000.0) / elapsedMs;
      _framesInWindow = 0;
      _fpsWindowStart = now;
      widget.onFpsChanged?.call(fps);
    }
    setState(() {
      _currentFrame = frameBytes;
      _hasError = false;
      _statusText = 'LIVE';
    });
  }

  void _scheduleRetry() {
    if (!mounted || !widget.isRunning) return;
    widget.onFpsChanged?.call(0.0);
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.isRunning) {
        _startStream();
      }
    });
  }

  @override
  void dispose() {
    _stopStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_currentFrame != null && !_hasError) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            _currentFrame!,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          ),
          // Subtle tactical reticle overlay
          IgnorePointer(
            child: Center(
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.primaryFixedDim.withOpacity(0.55),
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _hasError ? Icons.videocam_off_rounded : Icons.videocam_rounded,
            color: _hasError
                ? AppColors.tertiary
                : AppColors.primaryFixedDim,
            size: 28,
          ),
          const SizedBox(height: 6),
          Text(
            _statusText,
            style: AppStyles.labelMd(
              color: _hasError
                  ? AppColors.tertiary
                  : AppColors.inverseOnSurface,
              weight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            widget.streamUrl,
            style: AppStyles.labelSm(
              color: AppColors.inverseOnSurface.withOpacity(0.6),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

Future<bool> sendCamControlGetImpl(String streamUrl, String pathAndQuery) async {
  final uri = Uri.tryParse(streamUrl);
  if (uri == null || uri.host.isEmpty) return false;

  final ctrlUri = Uri.parse('http://${uri.host}$pathAndQuery');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final req = await client.getUrl(ctrlUri);
    final res = await req.close();
    await res.drain<void>();
    return res.statusCode >= 200 && res.statusCode < 300;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

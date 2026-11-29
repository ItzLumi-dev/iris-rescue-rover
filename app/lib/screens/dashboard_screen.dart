import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../services/mqtt_service.dart';
import '../widgets/header_bar.dart';
import '../widgets/footer_bar.dart';
import '../widgets/drive_control_card.dart';
import '../widgets/temperature_card.dart';
import '../widgets/speed_slider_card.dart';
import '../widgets/terminal_card.dart';
import '../widgets/actuator_card.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  int _lastSeenFbNonce = 0;
  bool _showFbBanner = false;
  Timer? _fbBannerTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _fbBannerTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _triggerFbBanner() {
    _fbBannerTimer?.cancel();
    setState(() => _showFbBanner = true);
    _fbBannerTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showFbBanner = false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Fail-safe: otomatis kirim EMERGENCY_STOP jika aplikasi di-minimize / ganti app
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      context
          .read<MqttService>()
          .emergencyStop(reason: 'Auto-STOP (App Background)');
    }
  }

  @override
  Widget build(BuildContext context) {
    final fbNonce = context.select<MqttService, int>((s) => s.fbToastNonce);
    if (fbNonce != _lastSeenFbNonce) {
      _lastSeenFbNonce = fbNonce;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _triggerFbBanner();
      });
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Stack(
        children: [
          SafeArea(
        // Top & bottom bars are hidden via SystemUiMode.immersiveSticky;
        // left & right SafeArea protects against landscape camera punch-hole/notch.
        top: false,
        bottom: false,
        left: true,
        right: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const double minVirtualWidth = 1340.0;
            const double minVirtualHeight = 620.0;

            final double safeMaxW = max(constraints.maxWidth, 320.0);
            final double safeMaxH = max(constraints.maxHeight, 200.0);

            final double scale = min(
              safeMaxW / minVirtualWidth,
              safeMaxH / minVirtualHeight,
            );

            final double virtualWidth = safeMaxW / scale;
            final double virtualHeight = safeMaxH / scale;

            return FittedBox(
              fit: BoxFit.contain,
              alignment: Alignment.center,
              child: SizedBox(
                width: virtualWidth,
                height: virtualHeight,
                child: const Column(
                  children: [
                    // 1. Top Tactical Header Bar
                    HeaderBar(),

                    // 2. Main 3-Column Dual-Thumb Cockpit (No-Scroll Full Height)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 10, 16, 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // LEFT THUMB ZONE: DRIVE NAVIGATION
                            Expanded(
                              flex: 3,
                              child: DriveControlCard(),
                            ),

                            SizedBox(width: 14),

                            // CENTER COMMAND, TELEMETRY & ESP32-CAM HUB
                            Expanded(
                              flex: 6,
                              child: Column(
                                children: [
                                  // Top Row: MLX90614 + MCC Checkpoint & PWM Speed Slider
                                  Expanded(
                                    flex: 42,
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(child: TemperatureCard()),
                                        SizedBox(width: 14),
                                        Expanded(child: SpeedSliderCard()),
                                      ],
                                    ),
                                  ),
                                  SizedBox(height: 10),
                                  // Bottom Row: ESP32-CAM Live Video <-> MQTT Terminal
                                  Expanded(
                                    flex: 58,
                                    child: TerminalCard(),
                                  ),
                                ],
                              ),
                            ),

                            SizedBox(width: 14),

                            // RIGHT THUMB ZONE: ACTUATOR / GRIPPER CLUSTER (HOLD-TO-MOVE)
                            Expanded(
                              flex: 3,
                              child: ActuatorCard(),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 3. Bottom Handheld Status Ribbon
                    FooterBar(),
                  ],
                ),
              ),
            );
          },
        ),
      ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            top: _showFbBanner ? 14 : -90,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_showFbBanner,
              child: Center(
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 420),
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.inverseSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0x99006A6A),
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x330B1C30),
                          blurRadius: 18,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: AppColors.secondary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.cloud_done_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Hotspot Terkirim ke Firebase!',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Data {"hotspot":true} berhasil masuk RTDB.',
                                style: TextStyle(
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () =>
                              setState(() => _showFbBanner = false),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Color(0xFF94A3B8),
                            size: 18,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

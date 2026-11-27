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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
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
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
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
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_colors.dart';
import '../constants/app_styles.dart';
import '../constants/mqtt_config.dart';
import '../services/mqtt_service.dart';

class ActuatorCard extends StatefulWidget {
  const ActuatorCard({super.key});

  @override
  State<ActuatorCard> createState() => _ActuatorCardState();
}

class _ActuatorCardState extends State<ActuatorCard> {
  String? _pressedAction;

  void _onHoldStart(BuildContext context, String action) {
    setState(() => _pressedAction = action);
    context.read<MqttService>().startGripperCommand(action);
  }

  void _onHoldEnd(BuildContext context) {
    if (_pressedAction != null) {
      setState(() => _pressedAction = null);
      context.read<MqttService>().releaseGripperCommand();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mqttService = context.watch<MqttService>();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppStyles.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Bar
          Row(
            children: [
              const Icon(
                Icons.precision_manufacturing_rounded,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'KONTROL LENGAN & CAPIT',
                    style: AppStyles.labelMd(
                      color: AppColors.onSurface,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: mqttService.isEspOnline
                      ? AppColors.secondaryContainer
                      : AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(9999),
                ),
                child: Text(
                  mqttService.isEspOnline ? 'HOLD MODE' : 'OFFLINE',
                  style: AppStyles.labelSm(
                    color: mqttService.isEspOnline
                        ? AppColors.onSecondaryContainer
                        : AppColors.onSurfaceVariant,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),
          const Divider(height: 1, color: AppColors.chassisBorder),
          const SizedBox(height: 14),

          // Section 1: Lengan Robot (Pin 16 di troublemaker_2)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.vertical_align_center_rounded,
                    size: 17,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'LENGAN ROBOT',
                    style: AppStyles.labelMd(
                      color: AppColors.onSurface,
                      weight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Text(
                '${mqttService.armAngle}° · TAHAN',
                style: AppStyles.labelSm(
                  color: AppColors.secondary,
                  weight: FontWeight.w700,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Lengan Buttons Grid (NAIK / TURUN - Hold-to-Move + CAPIT_STOP)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _buildTactileHoldButton(
                    context: context,
                    action: MqttConfig.cmdCapitNaik,
                    label: 'NAIK',
                    icon: Icons.arrow_upward_rounded,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildTactileHoldButton(
                    context: context,
                    action: MqttConfig.cmdCapitTurun,
                    label: 'TURUN',
                    icon: Icons.arrow_downward_rounded,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // Section 2: Capit Robot (Pin 4 di troublemaker_2)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.front_hand_rounded,
                    size: 17,
                    color: AppColors.secondary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'CAPIT ROBOT',
                    style: AppStyles.labelMd(
                      color: AppColors.onSurface,
                      weight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Text(
                '${mqttService.gripAngle}° · ${mqttService.gripperStatus}',
                style: AppStyles.labelMd(
                  color: AppColors.secondary,
                  weight: FontWeight.w700,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Capit Buttons Grid (BUKA / JEPIT - Hold-to-Move + CAPIT_STOP)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _buildTactileHoldButton(
                    context: context,
                    action: MqttConfig.cmdCapitBuka,
                    label: 'BUKA',
                    icon: Icons.open_in_full_rounded,
                    color: AppColors.secondary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildTactileHoldButton(
                    context: context,
                    action: MqttConfig.cmdCapitTutup,
                    label: 'JEPIT',
                    icon: Icons.close_fullscreen_rounded,
                    color: AppColors.tertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTactileHoldButton({
    required BuildContext context,
    required String action,
    required String label,
    required IconData icon,
    required Color color,
  }) {
    final isPressed = _pressedAction == action;

    return Listener(
      onPointerDown: (_) => _onHoldStart(context, action),
      onPointerUp: (_) => _onHoldEnd(context),
      onPointerCancel: (_) => _onHoldEnd(context),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        transform: Matrix4.translationValues(0, isPressed ? 2 : 0, 0),
        decoration: BoxDecoration(
          color: isPressed
              ? AppColors.surfaceContainerHigh
              : AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isPressed ? color : color.withOpacity(0.28),
            width: 2,
          ),
          boxShadow: isPressed
              ? []
              : const [
                  BoxShadow(
                    color: Color(0xFFCBD5E1),
                    offset: Offset(0, 3),
                    blurRadius: 0,
                  ),
                  BoxShadow(
                    color: Color(0x0F0F172A),
                    offset: Offset(0, 4),
                    blurRadius: 8,
                  ),
                ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 6),
            Text(
              label,
              style: AppStyles.labelLg(color: color, weight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

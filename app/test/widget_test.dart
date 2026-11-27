import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stitch_esp32_robot_remote_ui/main.dart';
import 'package:stitch_esp32_robot_remote_ui/services/mqtt_service.dart';

void main() {
  testWidgets('IrisRobotRemoteApp smoke test (synced with Troublemaker GARUDA)',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => MqttService(autoConnect: false),
          ),
        ],
        child: const IrisRobotRemoteApp(),
      ),
    );
    expect(find.text('KONTROL PENGGERAK'), findsOneWidget);
    expect(find.text('MLX90614 IR SENSOR'), findsOneWidget);
    expect(find.text('ESP32-CAM'), findsOneWidget);
    expect(find.text('HOTSPOT'), findsOneWidget);
    expect(find.text('VICTIM'), findsOneWidget);
    expect(find.text('RESCUE'), findsOneWidget);
  });
}

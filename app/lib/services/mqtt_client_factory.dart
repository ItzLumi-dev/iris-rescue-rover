import 'package:mqtt_client/mqtt_client.dart';

import 'mqtt_client_factory_io.dart'
    if (dart.library.html) 'mqtt_client_factory_web.dart'
    if (dart.library.js_interop) 'mqtt_client_factory_web.dart' as impl;

/// Creates the right MQTT WSS client for the current platform:
/// - Android/iOS/Desktop: MqttServerClient with useWebSocket = true
/// - Web (Chrome preview): MqttBrowserClient
MqttClient createMqttWssClient({
  required String wssUrl,
  required String clientId,
  required int port,
}) {
  return impl.createMqttWssClientImpl(
    wssUrl: wssUrl,
    clientId: clientId,
    port: port,
  );
}

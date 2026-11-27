import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_browser_client.dart';

MqttClient createMqttWssClientImpl({
  required String wssUrl,
  required String clientId,
  required int port,
}) {
  final client = MqttBrowserClient.withPort(wssUrl, clientId, port);
  client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  return client;
}

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

MqttClient createMqttWssClientImpl({
  required String wssUrl,
  required String clientId,
  required int port,
}) {
  final client = MqttServerClient.withPort(wssUrl, clientId, port);
  client.useWebSocket = true;
  client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  client.connectTimeoutPeriod = 10000;
  return client;
}

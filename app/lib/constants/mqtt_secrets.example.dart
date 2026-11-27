/// Salin file ini menjadi "mqtt_secrets.dart" lalu isi kredensial EMQX Anda
class MqttSecrets {
  MqttSecrets._();

  static const String broker = 'your-broker.emqxsl.com';
  static const int port = 8084;
  static const String username = 'YOUR_MQTT_USERNAME';
  static const String password = 'YOUR_MQTT_PASSWORD';
}

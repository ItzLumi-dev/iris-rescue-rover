#pragma once

// Salin file ini menjadi "secrets.h" lalu isi kredensial Anda sebelum upload ke ESP32
const char* WIFI_SSID     = "NAMA_WIFI_ANDA";
const char* WIFI_PASSWORD = "PASSWORD_WIFI_ANDA";

const char* MQTT_BROKER   = "your-broker.emqxsl.com";
const int   MQTT_PORT     = 8883;
const char* MQTT_USER     = "USERNAME_MQTT";
const char* MQTT_PASS     = "PASSWORD_MQTT";

const char* FIREBASE_URL =
  "https://your-project-default-rtdb.firebaseio.com/missions/team08.json";

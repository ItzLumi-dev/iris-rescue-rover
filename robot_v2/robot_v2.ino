/**
 * @file robot_v2.ino
 * @brief IRIS ESP32 Robot Controller Firmware (L298N, 2-DOF Servo, MLX90614, RTC, SD, OLED, Firebase).
 *
 * MQTT Subscribe Topics:
 *   - garuda/iot_iris_ab5c9/kendali       : MAJU, MUNDUR, KIRI, KANAN, STOP, CAPIT_NAIK, CAPIT_TURUN, CAPIT_BUKA, CAPIT_TUTUP, PING
 *   - garuda/iot_iris_ab5c9/kendali/speed : PWM duty cycle ("0" .. "255")
 *
 * MQTT Publish Topics:
 *   - garuda/iot_iris_ab5c9/sensor/suhu   : Object temperature in Celsius (e.g. "32.5")
 *   - garuda/iot_iris_ab5c9/status/diag   : Hardware diagnostics (e.g. "SD:OK,RTC:OK")
 *
 * Dependencies: PubSubClient, ESP32Servo, Adafruit MLX90614, RTClib, Adafruit SSD1306, Adafruit GFX
 * Target: ESP32 Arduino Core v2.x / v3.x
 */

#include <WiFi.h>
#include <WiFiManager.h>
#include <Preferences.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <PubSubClient.h>
#include <ESP32Servo.h>
#include <Wire.h>
#include <Adafruit_MLX90614.h>
#include <RTClib.h>
#include <SPI.h>
#include <SD.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <time.h>
#include "secrets.h"

// 1. KONFIGURASI TOPIK MQTT
const char* TOPIC_CONTROL = "garuda/iot_iris_ab5c9/kendali";
const char* TOPIC_SPEED   = "garuda/iot_iris_ab5c9/kendali/speed";
const char* TOPIC_TEMP    = "garuda/iot_iris_ab5c9/sensor/suhu";
const char* TOPIC_DIAG    = "garuda/iot_iris_ab5c9/status/diag";

// 2. KONFIGURASI PIN
const int PIN_ENA = 15;
const int PIN_IN1 = 2;
const int PIN_IN2 = 4;
const int PIN_IN3 = 16;
const int PIN_IN4 = 17;
const int PIN_ENB = 12;

const int PWM_FREQ       = 1000;
const int PWM_RESOLUTION = 8;
const int PWM_CH_LEFT    = 4;
const int PWM_CH_RIGHT   = 5;

const int PIN_SERVO_ARM  = 14;
const int PIN_SERVO_GRIP = 27;

const int PIN_I2C_SDA    = 21;
const int PIN_I2C_SCL    = 22;

const int   PIN_SD_CS    = 5;
String      sdLogFile    = "/LOG_0001.CSV";

const int PIN_LED_STATUS = 26;

// 3. PARAMETER AKTUATOR, SUHU & TIMING
const int   ARM_MIN_ANGLE     = 10;
const int   ARM_MAX_ANGLE     = 180;
const int   ARM_STEP_ANGLE    = 4;

const int   GRIP_MIN_ANGLE    = 40;
const int   GRIP_MAX_ANGLE    = 180;
const int   GRIP_STEP_ANGLE   = 4;
float tempDangerLimit = 40.0;

const unsigned long INTERVAL_TEMP_MS             = 1000;
const unsigned long INTERVAL_DIAG_MS             = 5000;
const unsigned long INTERVAL_RECONNECT_MS        = 3000;
const unsigned long INTERVAL_LED_BLINK_MS        = 300;
const unsigned long PING_TIMEOUT_MS              = 6000;
const unsigned long DRIVE_COMMAND_TIMEOUT_MS     = 1500;
const unsigned long LOG_SPEED_MIN_INTERVAL       = 500;
const unsigned long LOG_OVERHEAT_INTERVAL        = 5000;
const unsigned long INTERVAL_FIREBASE_HOTSPOT_MS = 5000;
const unsigned long INTERVAL_NTP_RESYNC_MS       = 6UL * 60UL * 60UL * 1000UL;

// 4. OBJEK & STATE GLOBAL
WiFiClientSecure espClient;
PubSubClient     mqttClient(espClient);
WiFiManager     wifiManager;
const char* WIFI_AP_NAME = "IRIS-ROVER-AP";
const char* WIFI_AP_PASS = "akugatau";

Servo servoArm;
Servo servoGrip;

Adafruit_MLX90614 mlx = Adafruit_MLX90614();
RTC_DS3231        rtc;

int    currentSpeed    = 180;
String currentDrive    = "STOP";
int    armAngle        = 180;
int    gripAngle       = 180;
float  lastValidTemp   = 30.0;

bool sdReady           = false;
bool rtcReady          = false;
bool mlxReady          = false;
bool hotspotNotified   = false;
bool ntpSynced         = false;
unsigned long lastNtpSyncMs = 0;

// OLED SSD1306 128x64
const int           OLED_WIDTH       = 128;
const int           OLED_HEIGHT      = 64;
const uint8_t       OLED_ADDR        = 0x3C;
const unsigned long INTERVAL_OLED_MS = 1000;

Adafruit_SSD1306 oled(OLED_WIDTH, OLED_HEIGHT, &Wire, -1);
bool          oledReady  = false;
unsigned long lastOledMs = 0;

unsigned long lastTempPublishMs     = 0;
unsigned long lastDiagPublishMs     = 0;
unsigned long lastReconnectMs       = 0;
unsigned long lastLedToggleMs       = 0;
unsigned long lastHeartbeatMs       = 0;
unsigned long lastDriveCommandMs    = 0;
unsigned long lastSpeedLogMs        = 0;
unsigned long lastOverheatLogMs     = 0;
unsigned long lastFirebaseHotspotMs = 0;
unsigned long lastWifiApCheckMs     = 0;
int           pendingSpeedLog       = -1;
bool          ledState              = false;

void publishDiagnostics();

// 5. HELPER PWM (CORE v2.x & v3.x)
void setupMotorPwm() {
  pinMode(PIN_IN1, OUTPUT);
  pinMode(PIN_IN2, OUTPUT);
  pinMode(PIN_IN3, OUTPUT);
  pinMode(PIN_IN4, OUTPUT);

#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcAttachChannel(PIN_ENA, PWM_FREQ, PWM_RESOLUTION, PWM_CH_LEFT);
  ledcAttachChannel(PIN_ENB, PWM_FREQ, PWM_RESOLUTION, PWM_CH_RIGHT);
#else
  ledcSetup(PWM_CH_LEFT, PWM_FREQ, PWM_RESOLUTION);
  ledcSetup(PWM_CH_RIGHT, PWM_FREQ, PWM_RESOLUTION);
  ledcAttachPin(PIN_ENA, PWM_CH_LEFT);
  ledcAttachPin(PIN_ENB, PWM_CH_RIGHT);
#endif
}

void writeMotorPwm(int leftDuty, int rightDuty) {
  leftDuty  = constrain(leftDuty, 0, 255);
  rightDuty = constrain(rightDuty, 0, 255);

#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWrite(PIN_ENA, leftDuty);
  ledcWrite(PIN_ENB, rightDuty);
#else
  ledcWrite(PWM_CH_LEFT, leftDuty);
  ledcWrite(PWM_CH_RIGHT, rightDuty);
#endif
}

// 6. KONTROL MOTOR
void motorStop() {
  currentDrive = "STOP";
  digitalWrite(PIN_IN1, LOW);
  digitalWrite(PIN_IN2, LOW);
  digitalWrite(PIN_IN3, LOW);
  digitalWrite(PIN_IN4, LOW);
  writeMotorPwm(0, 0);
}

void applyDriveCommand(const String& cmd) {
  currentDrive = cmd;

  if (cmd == "MAJU") {
    digitalWrite(PIN_IN1, HIGH);
    digitalWrite(PIN_IN2, LOW);
    digitalWrite(PIN_IN3, HIGH);
    digitalWrite(PIN_IN4, LOW);
    writeMotorPwm(currentSpeed, currentSpeed);
  } else if (cmd == "MUNDUR") {
    digitalWrite(PIN_IN1, LOW);
    digitalWrite(PIN_IN2, HIGH);
    digitalWrite(PIN_IN3, LOW);
    digitalWrite(PIN_IN4, HIGH);
    writeMotorPwm(currentSpeed, currentSpeed);
  } else if (cmd == "KANAN") {
    digitalWrite(PIN_IN1, LOW);
    digitalWrite(PIN_IN2, HIGH);
    digitalWrite(PIN_IN3, HIGH);
    digitalWrite(PIN_IN4, LOW);
    writeMotorPwm(currentSpeed, currentSpeed);
  } else if (cmd == "KIRI") {
    digitalWrite(PIN_IN1, HIGH);
    digitalWrite(PIN_IN2, LOW);
    digitalWrite(PIN_IN3, LOW);
    digitalWrite(PIN_IN4, HIGH);
    writeMotorPwm(currentSpeed, currentSpeed);
  } else {
    motorStop();
  }
}

// 7. AKTUATOR LENGAN & CAPIT
void applyActuatorCommand(const String& cmd) {
  bool moved = false;
  if (cmd == "CAPIT_NAIK") {
    armAngle = constrain(armAngle - ARM_STEP_ANGLE, ARM_MIN_ANGLE, ARM_MAX_ANGLE);
    servoArm.write(armAngle);
    Serial.printf("[ACTUATOR] Lengan NAIK -> %d deg\n", armAngle);
    moved = true;
  } else if (cmd == "CAPIT_TURUN") {
    armAngle = constrain(armAngle + ARM_STEP_ANGLE, ARM_MIN_ANGLE, ARM_MAX_ANGLE);
    servoArm.write(armAngle);
    Serial.printf("[ACTUATOR] Lengan TURUN -> %d deg\n", armAngle);
    moved = true;
  } else if (cmd == "CAPIT_BUKA") {
    gripAngle = constrain(gripAngle + GRIP_STEP_ANGLE, GRIP_MIN_ANGLE, GRIP_MAX_ANGLE);
    servoGrip.write(gripAngle);
    Serial.printf("[ACTUATOR] Capit BUKA -> %d deg\n", gripAngle);
    moved = true;
  } else if (cmd == "CAPIT_TUTUP") {
    gripAngle = constrain(gripAngle - GRIP_STEP_ANGLE, GRIP_MIN_ANGLE, GRIP_MAX_ANGLE);
    servoGrip.write(gripAngle);
    Serial.printf("[ACTUATOR] Capit TUTUP -> %d deg\n", gripAngle);
    moved = true;
  }
  if (moved) publishDiagnostics();
}

// 8. RTC TIMESTAMP & LOGGING MICROSD
String getTimestamp() {
  struct tm timeinfo;
  if (getLocalTime(&timeinfo, 0)) {
    char buf[24];
    snprintf(buf, sizeof(buf), "%04d-%02d-%02dT%02d:%02d:%02dZ",
             timeinfo.tm_year + 1900, timeinfo.tm_mon + 1, timeinfo.tm_mday,
             timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
    return String(buf);
  }
  if (rtcReady && !rtc.lostPower()) {
    DateTime now = rtc.now();
    if (now.year() >= 2024) {
      char buf[24];
      snprintf(buf, sizeof(buf), "%04d-%02d-%02dT%02d:%02d:%02dZ",
               now.year(), now.month(), now.day(),
               now.hour(), now.minute(), now.second());
      return String(buf);
    }
  }
  return "0000-00-00T00:00:00Z";
}

void initMicroSD() {
  if (!SD.begin(PIN_SD_CS)) {
    sdReady = false;
    Serial.println("[SD] GAGAL / MicroSD tidak terdeteksi.");
    return;
  }

  sdReady = true;
  Serial.println("[SD] MicroSD OK!");

  // Auto-increment filename agar log sesi sebelumnya tidak tertimpa/korup saat reset
  char fname[20];
  for (int idx = 1; idx <= 9999; idx++) {
    snprintf(fname, sizeof(fname), "/LOG_%04d.CSV", idx);
    if (!SD.exists(fname)) {
      sdLogFile = String(fname);
      break;
    }
  }

  File f = SD.open(sdLogFile, FILE_WRITE);
  if (f) {
    f.println("timestamp,event,payload,pwm,temp_obj_c");
    f.flush();
    f.close();
    Serial.printf("[SD] Logging ke %s\n", sdLogFile.c_str());
  }
}

void logToSD(const String& eventType, const String& payload) {
  if (!sdReady) return;

  File f = SD.open(sdLogFile, FILE_APPEND);
  if (f) {
    f.printf("%s,%s,%s,%d,%.1f\n",
             getTimestamp().c_str(),
             eventType.c_str(),
             payload.c_str(),
             currentSpeed,
             lastValidTemp);
    f.flush();
    f.close();
  }
}

void logSpeedThrottled(int speed) {
  unsigned long now = millis();
  if (now - lastSpeedLogMs >= LOG_SPEED_MIN_INTERVAL) {
    lastSpeedLogMs = now;
    pendingSpeedLog = -1;
    logToSD("SPEED", String(speed));
  } else {
    pendingSpeedLog = speed;
  }
}

void flushPendingSpeedLog() {
  if (pendingSpeedLog < 0) return;
  unsigned long now = millis();
  if (now - lastSpeedLogMs >= LOG_SPEED_MIN_INTERVAL) {
    lastSpeedLogMs = now;
    logToSD("SPEED", String(pendingSpeedLog));
    pendingSpeedLog = -1;
  }
}

// 9. DIAGNOSTIK & OLED
String buildDiagnosticPayload() {
  char buf[80];
  snprintf(buf, sizeof(buf), "SD:%s,RTC:%s,ARM:%d,GRIP:%d,FB:%d,LIM:%.1f",
           sdReady ? "OK" : "ERR",
           rtcReady ? "OK" : "ERR",
           armAngle,
           gripAngle,
           hotspotNotified ? 1 : 0,
           tempDangerLimit);
  return String(buf);
}

void publishDiagnostics() {
  if (!mqttClient.connected()) return;
  String payload = buildDiagnosticPayload();
  mqttClient.publish(TOPIC_DIAG, payload.c_str());
}

void initOled() {
  oledReady = oled.begin(SSD1306_SWITCHCAPVCC, OLED_ADDR);
  if (!oledReady) {
    Serial.println("[OLED] GAGAL / tidak terdeteksi (cek alamat 0x3C / 0x3D).");
    return;
  }
  Serial.println("[OLED] SSD1306 OK!");
  oled.clearDisplay();
  oled.setTextSize(1);
  oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(0, 20);
  oled.println("IRIS ESP32 ROBOT");
  oled.println("Booting...");
  oled.display();
}

bool syncTimeFromNtp() {
  if (WiFi.status() != WL_CONNECTED) return false;

  configTzTime("WIB-7", "pool.ntp.org", "time.nist.gov");
  struct tm timeinfo;
  if (!getLocalTime(&timeinfo, 3000)) {
    Serial.println("[NTP] Sinkronisasi waktu gagal.");
    return false;
  }

  if (rtcReady) {
    rtc.adjust(DateTime(timeinfo.tm_year + 1900, timeinfo.tm_mon + 1,
                        timeinfo.tm_mday, timeinfo.tm_hour,
                        timeinfo.tm_min, timeinfo.tm_sec));
  }

  ntpSynced = true;
  lastNtpSyncMs = millis();
  Serial.printf("[NTP] Waktu WIB: %02d:%02d:%02d %02d-%02d-%04d\n",
                timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec,
                timeinfo.tm_mday, timeinfo.tm_mon + 1, timeinfo.tm_year + 1900);
  return true;
}

void updateOled() {
  if (!oledReady) return;

  unsigned long now = millis();
  if (now - lastOledMs < INTERVAL_OLED_MS) return;
  lastOledMs = now;

  char line[24];
  oled.clearDisplay();
  oled.setTextSize(1);
  oled.setTextColor(SSD1306_WHITE);

  oled.setCursor(0, 0);
  if (WiFi.status() == WL_CONNECTED) {
    snprintf(line, sizeof(line), "WiFi:OK %ddBm", WiFi.RSSI());
  } else {
    snprintf(line, sizeof(line), "WiFi:PUTUS");
  }
  oled.print(line);

  oled.setCursor(0, 9);
  snprintf(line, sizeof(line), "MQTT:%s", mqttClient.connected() ? "OK" : "PUTUS");
  oled.print(line);

  oled.setCursor(0, 18);
  snprintf(line, sizeof(line), "SD:%s RTC:%s MLX:%s",
           sdReady ? "OK" : "ERR", rtcReady ? "OK" : "ERR", mlxReady ? "OK" : "ERR");
  oled.print(line);

  oled.setTextSize(2);
  oled.setCursor(0, 28);
  snprintf(line, sizeof(line), "%.1fC", lastValidTemp);
  oled.print(line);
  oled.setTextSize(1);
  if (lastValidTemp >= tempDangerLimit) {
    oled.setCursor(72, 32);
    oled.print("PANAS!");
  }

  oled.setCursor(0, 46);
  snprintf(line, sizeof(line), "%s PWM:%d", currentDrive.c_str(), currentSpeed);
  oled.print(line);

  oled.setCursor(0, 56);
  struct tm timeinfo;
  if (getLocalTime(&timeinfo, 0)) {
    snprintf(line, sizeof(line), "%04d-%02d-%02d %02d:%02d:%02d",
             timeinfo.tm_year + 1900, timeinfo.tm_mon + 1, timeinfo.tm_mday,
             timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
  } else if (rtcReady && !rtc.lostPower()) {
    DateTime t = rtc.now();
    if (t.year() >= 2024) {
      snprintf(line, sizeof(line), "%04d-%02d-%02d %02d:%02d:%02d",
               t.year(), t.month(), t.day(), t.hour(), t.minute(), t.second());
    } else {
      snprintf(line, sizeof(line), "0000-00-00 00:00:00");
    }
  } else {
    snprintf(line, sizeof(line), "0000-00-00 00:00:00");
  }
  oled.print(line);

  oled.display();
}

// 10. FIREBASE HOTSPOT TRIGGER (SAAT SUHU >= 40.0 C)
bool sendFirebaseHotspotPatch() {
  WiFiClientSecure fbClient;
  fbClient.setInsecure();

  HTTPClient http;
  http.setTimeout(8000);
  if (!http.begin(fbClient, FIREBASE_URL)) {
    Serial.println("[FIREBASE] Gagal inisialisasi koneksi HTTPS.");
    return false;
  }

  http.addHeader("Content-Type", "application/json");
  int httpResponseCode = http.PATCH("{\"hotspot\":true}");
  String respBody = http.getString();
  http.end();

  if (httpResponseCode >= 200 && httpResponseCode < 300) {
    Serial.printf("[FIREBASE] HTTP Response: %d | Hotspot berhasil dikirim! (%s)\n",
                  httpResponseCode, respBody.c_str());
    return true;
  }

  Serial.printf("[FIREBASE] Gagal (%d: %s) | Body: %s | FreeHeap: %u\n",
                httpResponseCode,
                http.errorToString(httpResponseCode).c_str(),
                respBody.c_str(),
                ESP.getFreeHeap());
  return false;
}

void kirimDataHotspot() {
  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("[FIREBASE] WiFi tidak terhubung!");
    return;
  }

  Serial.printf("[FIREBASE] Mengirim hotspot (FreeHeap: %u)...\n", ESP.getFreeHeap());
  bool ok = sendFirebaseHotspotPatch();

  // Fallback jika gagal karena RAM TLS penuh saat MQTTS aktif:
  // putuskan MQTT sebentar untuk membebaskan heap TLS, kirim Firebase, lalu reconnect otomatis.
  if (!ok && mqttClient.connected()) {
    Serial.println("[FIREBASE] Retry dengan membebaskan TLS heap MQTT sementara...");
    mqttClient.disconnect();
    delay(100);
    ok = sendFirebaseHotspotPatch();
  }

  if (ok) {
    hotspotNotified = true;
    logToSD("MISSION", "HOTSPOT_SENT");
    publishDiagnostics();
  }
}

// 11. CALLBACK MQTT
bool isDigitsOnly(const String& s) {
  if (s.length() == 0) return false;
  for (unsigned int i = 0; i < s.length(); i++) {
    if (!isDigit(s[i])) return false;
  }
  return true;
}

void onMqttMessage(char* topic, byte* payload, unsigned int length) {
  String msg;
  msg.reserve(length + 1);
  for (unsigned int i = 0; i < length; i++) {
    msg += static_cast<char>(payload[i]);
  }
  msg.trim();

  String topicStr(topic);

  if (topicStr == TOPIC_CONTROL) {
    lastHeartbeatMs = millis();

    if (msg == "PING") {
      publishDiagnostics();
      return;
    }

    Serial.printf("[MQTT RX] %s -> %s\n", topic, msg.c_str());

    if (msg == "MAJU" || msg == "MUNDUR" || msg == "KIRI" || msg == "KANAN" || msg == "STOP") {
      if (msg == "STOP") {
        lastDriveCommandMs = millis();
        motorStop();
      } else {
        lastDriveCommandMs = millis();
        applyDriveCommand(msg);
      }
      logToSD("DRIVE", msg);
    } else if (msg == "CAPIT_NAIK" || msg == "CAPIT_TURUN" || msg == "CAPIT_BUKA" || msg == "CAPIT_TUTUP") {
      applyActuatorCommand(msg);
      logToSD("ACTUATOR", msg);
    } else if (msg.startsWith("TEMP_LIMIT:")) {
      float newLimit = msg.substring(11).toFloat();
      if (newLimit >= 25.0 && newLimit <= 100.0) {
        tempDangerLimit = newLimit;
        Preferences prefs;
        if (prefs.begin("iris_cfg", false)) {
          prefs.putFloat("temp_limit", tempDangerLimit);
          prefs.end();
        }
        Serial.printf("[CFG] Batas suhu Hotspot diubah -> %.1f C\n", tempDangerLimit);
        logToSD("CFG", String("TEMP_LIMIT:") + String(tempDangerLimit, 1));
        publishDiagnostics();
      }
    } else if (msg == "WIFI_RESET") {
      motorStop();
      wifiManager.resetSettings();
      Serial.println("[WIFI] Kredensial WiFi dihapus -> Portal WiFi dibuka...");
      WiFi.disconnect(true, true);
      WiFi.mode(WIFI_AP_STA);
      wifiManager.setConfigPortalBlocking(false);
      wifiManager.setConfigPortalTimeout(0);
      wifiManager.setCaptivePortalEnable(false);
      wifiManager.startConfigPortal(WIFI_AP_NAME, WIFI_AP_PASS);
    }
    return;
  }

  if (topicStr == TOPIC_SPEED) {
    if (!isDigitsOnly(msg)) {
      Serial.printf("[MQTT RX] Speed tidak valid: '%s' (diabaikan)\n", msg.c_str());
      return;
    }

    currentSpeed = constrain(msg.toInt(), 0, 255);
    Serial.printf("[MQTT RX] Speed PWM -> %d / 255\n", currentSpeed);

    if (currentDrive != "STOP") {
      applyDriveCommand(currentDrive);
    }
    logSpeedThrottled(currentSpeed);
  }
}

// 12. KONEKSI WIFI & MQTT (WiFiManager Captive Portal)
void triggerWifiPortalReset() {
  motorStop();
  if (oledReady) {
    oled.clearDisplay();
    oled.setTextSize(1);
    oled.setTextColor(SSD1306_WHITE);
    oled.setCursor(0, 12);
    oled.println("PORTAL WIFI!");
    oled.println("Buka AP:");
    oled.println(WIFI_AP_NAME);
    oled.println("IP: 192.168.4.1");
    oled.display();
  }
  wifiManager.resetSettings();
  WiFi.disconnect(true, true);
  WiFi.mode(WIFI_AP_STA);
  wifiManager.setConfigPortalBlocking(false);
  wifiManager.setConfigPortalTimeout(0);
  wifiManager.setCaptivePortalEnable(false);
  wifiManager.startConfigPortal(WIFI_AP_NAME, WIFI_AP_PASS);
  Serial.println("[WIFI] Portal WiFi aktif tanpa mematikan AP.");
}

void connectWiFi() {
  pinMode(0, INPUT_PULLUP);
  WiFi.mode(WIFI_AP_STA);
  WiFi.setSleep(false);

  if (digitalRead(0) == LOW) {
    Serial.println("[WIFI] Tombol BOOT ditahan -> Reset WiFiManager...");
    wifiManager.resetSettings();
  }

  if (oledReady) {
    oled.clearDisplay();
    oled.setTextSize(1);
    oled.setTextColor(SSD1306_WHITE);
    oled.setCursor(0, 8);
    oled.println("WIFI SETUP");
    oled.print("AP: ");
    oled.println(WIFI_AP_NAME);
    oled.println("192.168.4.1");
    oled.display();
  }

  wifiManager.setConnectTimeout(15);
  wifiManager.setConfigPortalBlocking(false);
  wifiManager.setConfigPortalTimeout(0);
  wifiManager.setCaptivePortalEnable(false);

  Serial.println("[WIFI] Memulai WiFiManager...");
  bool connected = wifiManager.autoConnect(WIFI_AP_NAME, WIFI_AP_PASS);
  if (connected && WiFi.status() == WL_CONNECTED) {
    Serial.printf("\n[WIFI] Terhubung! SSID: %s | IP: %s | RSSI: %d dBm\n",
                  WiFi.SSID().c_str(), WiFi.localIP().toString().c_str(), WiFi.RSSI());
  } else {
    Serial.printf("[WIFI] AP aktif: %s | http://192.168.4.1\n", WIFI_AP_NAME);
  }

  if (!wifiManager.getConfigPortalActive()) {
    wifiManager.setConfigPortalBlocking(false);
    wifiManager.setConfigPortalTimeout(0);
    wifiManager.setCaptivePortalEnable(false);
    wifiManager.startConfigPortal(WIFI_AP_NAME, WIFI_AP_PASS);
  }

  WiFi.setSleep(false);
  digitalWrite(PIN_LED_STATUS, HIGH);
}

void maintainMqttConnection() {
  if (WiFi.status() != WL_CONNECTED) {
    if (currentDrive != "STOP") motorStop();
    return;
  }

  if (mqttClient.connected()) {
    digitalWrite(PIN_LED_STATUS, HIGH);
    return;
  }

  if (currentDrive != "STOP") {
    motorStop();
    Serial.println("[SAFETY] MQTT terputus -> Motor otomatis STOP!");
  }

  unsigned long now = millis();
  if (now - lastLedToggleMs >= INTERVAL_LED_BLINK_MS) {
    lastLedToggleMs = now;
    ledState = !ledState;
    digitalWrite(PIN_LED_STATUS, ledState);
  }

  if (now - lastReconnectMs < INTERVAL_RECONNECT_MS) return;
  lastReconnectMs = now;

  String clientId = "esp32_iris_" + String((uint32_t)ESP.getEfuseMac(), HEX);
  Serial.printf("[MQTT] Menghubungkan ke %s:%d sebagai %s...\n",
                MQTT_BROKER, MQTT_PORT, clientId.c_str());

  if (mqttClient.connect(clientId.c_str(), MQTT_USER, MQTT_PASS)) {
    Serial.println("[MQTT] Terhubung ke EMQX Cloud (MQTTS TLS)!");
    mqttClient.subscribe(TOPIC_CONTROL);
    mqttClient.subscribe(TOPIC_SPEED);
    Serial.printf("[MQTT] Subscribed: %s & %s\n", TOPIC_CONTROL, TOPIC_SPEED);

    motorStop();
    mqttClient.publish(TOPIC_CONTROL, "STOP", true);
    mqttClient.publish(TOPIC_CONTROL, "STOP", false);
    lastHeartbeatMs = millis();
    publishDiagnostics();
    logToSD("SYS", "MQTT_CONNECTED");
  } else {
    Serial.printf("[MQTT] Gagal connect, rc=%d. Coba lagi 3 detik...\n", mqttClient.state());
  }
}

// 13. SENSOR SUHU MLX90614 & AUTO-KIRIM FIREBASE
void handleTemperatureSensor() {
  unsigned long now = millis();
  if (now - lastTempPublishMs < INTERVAL_TEMP_MS) return;
  lastTempPublishMs = now;

  if (!mlxReady) {
    mlxReady = mlx.begin();
    if (!mlxReady) {
      Serial.println("[MLX90614] Peringatan: Sensor tidak terdeteksi di I2C (0x5A)!");
      return;
    }
  }

  double objTempC = mlx.readObjectTempC();
  double ambTempC = mlx.readAmbientTempC();

  if (!isnan(objTempC) && objTempC > -40.0 && objTempC < 380.0) {
    lastValidTemp = static_cast<float>(objTempC);

    char payload[12];
    snprintf(payload, sizeof(payload), "%.1f", objTempC);

    if (mqttClient.connected()) {
      mqttClient.publish(TOPIC_TEMP, payload);
    }

    Serial.printf("[MLX90614] Objek: %s C | Ambient: %.1f C\n", payload, ambTempC);

    if (objTempC >= tempDangerLimit) {
      Serial.printf("[ALERT] SUHU BAHAYA PANAS (>= %.1f C)!\n", tempDangerLimit);
      if (now - lastOverheatLogMs >= LOG_OVERHEAT_INTERVAL) {
        lastOverheatLogMs = now;
        logToSD("OVERHEAT", payload);
      }
      if (!hotspotNotified && (now - lastFirebaseHotspotMs >= INTERVAL_FIREBASE_HOTSPOT_MS)) {
        lastFirebaseHotspotMs = now;
        kirimDataHotspot();
      }
    } else if (objTempC < (tempDangerLimit - 2.0) && hotspotNotified) {
      // Reset flag jika suhu sudah turun di bawah (batas - 2.0 C) agar bisa kirim ulang saat panas lagi
      hotspotNotified = false;
      publishDiagnostics();
    }
  } else {
    Serial.println("[MLX90614] Pembacaan tidak valid (NaN / di luar rentang).");
  }
}

// 14. SETUP & LOOP
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n[BOOT] IRIS ESP32 Robot Controller initializing...");

  {
    Preferences prefs;
    if (prefs.begin("iris_cfg", true)) {
      tempDangerLimit = prefs.getFloat("temp_limit", 40.0);
      prefs.end();
    }
    Serial.printf("[CFG] Batas suhu Hotspot aktif: %.1f C\n", tempDangerLimit);
  }

  pinMode(PIN_LED_STATUS, OUTPUT);
  digitalWrite(PIN_LED_STATUS, LOW);

  setupMotorPwm();
  motorStop();

  ESP32PWM::allocateTimer(0);
  ESP32PWM::allocateTimer(1);
  servoArm.setPeriodHertz(50);
  servoGrip.setPeriodHertz(50);
  servoArm.attach(PIN_SERVO_ARM, 500, 2400);
  servoGrip.attach(PIN_SERVO_GRIP, 500, 2400);
  servoArm.write(armAngle);
  servoGrip.write(gripAngle);

  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  Wire.setClock(100000);

  initOled();

  if (mlx.begin()) {
    mlxReady = true;
    Serial.println("[MLX90614] Sensor Inframerah OK (I2C 0x5A)!");
  } else {
    mlxReady = false;
    Serial.println("[MLX90614] GAGAL / tidak terdeteksi di SDA=21, SCL=22.");
  }

  if (rtc.begin()) {
    rtcReady = true;
    Serial.println("[RTC] DS3231 OK (I2C 0x68)!");
  } else {
    rtcReady = false;
    Serial.println("[RTC] GAGAL / DS3231 tidak terdeteksi.");
  }

  initMicroSD();
  logToSD("BOOT", buildDiagnosticPayload());

  connectWiFi();
  if (WiFi.status() == WL_CONNECTED && rtcReady && rtc.lostPower()) {
    configTime(7 * 3600, 0, "pool.ntp.org", "time.nist.gov");
    struct tm timeinfo;
    if (getLocalTime(&timeinfo, 3000)) {
      rtc.adjust(DateTime(timeinfo.tm_year + 1900, timeinfo.tm_mon + 1,
                          timeinfo.tm_mday, timeinfo.tm_hour,
                          timeinfo.tm_min, timeinfo.tm_sec));
      Serial.println("[NTP] RTC lostPower -> waktu disinkronkan ke NTP (WIB).");
    }
  }

  espClient.setInsecure();
  mqttClient.setServer(MQTT_BROKER, MQTT_PORT);
  mqttClient.setCallback(onMqttMessage);
  mqttClient.setKeepAlive(20);
  mqttClient.setBufferSize(512);

  lastHeartbeatMs = millis();
}

void loop() {
  wifiManager.process();

  if (WiFi.status() == WL_CONNECTED) {
    unsigned long nowSync = millis();
    if (!ntpSynced || nowSync - lastNtpSyncMs >= INTERVAL_NTP_RESYNC_MS) {
      syncTimeFromNtp();
    }
  }

  unsigned long nowWifi = millis();
  if (nowWifi - lastWifiApCheckMs >= 5000) {
    lastWifiApCheckMs = nowWifi;
    if (WiFi.getMode() != WIFI_AP_STA) {
      WiFi.mode(WIFI_AP_STA);
    }
    if (WiFi.softAPSSID().length() == 0) {
      WiFi.softAP(WIFI_AP_NAME, WIFI_AP_PASS);
    }
  }

  // Tekan tahan tombol BOOT (GPIO 0) 2 detik atau kirim "WIFI_RESET" di Serial untuk ganti hotspot
  static unsigned long bootHoldStart = 0;
  if (digitalRead(0) == LOW) {
    if (bootHoldStart == 0) bootHoldStart = millis();
    else if (millis() - bootHoldStart >= 2000) triggerWifiPortalReset();
  } else {
    bootHoldStart = 0;
  }
  if (Serial.available()) {
    String serCmd = Serial.readStringUntil('\n');
    serCmd.trim();
    if (serCmd == "WIFI_RESET") triggerWifiPortalReset();
  }

  if (WiFi.status() != WL_CONNECTED) {
    if (currentDrive != "STOP") motorStop();
    static unsigned long lastWifiRetry = 0;
    if (millis() - lastWifiRetry >= 5000) {
      lastWifiRetry = millis();
      Serial.println("[WIFI] Terputus, mencoba reconnect...");
      WiFi.reconnect();
    }
  }

  maintainMqttConnection();
  if (mqttClient.connected()) {
    mqttClient.loop();
  }

  if (currentDrive != "STOP" && millis() - lastDriveCommandMs > DRIVE_COMMAND_TIMEOUT_MS) {
    motorStop();
    Serial.println("[SAFETY] Perintah arah tidak diperbarui -> Motor STOP!");
    logToSD("SAFETY", "DRIVE_COMMAND_TIMEOUT");
  }

  if (currentDrive != "STOP" && millis() - lastHeartbeatMs > PING_TIMEOUT_MS) {
    motorStop();
    Serial.println("[SAFETY] Heartbeat aplikasi hilang -> Motor STOP!");
    logToSD("SAFETY", "HEARTBEAT_LOST");
  }

  handleTemperatureSensor();
  flushPendingSpeedLog();
  updateOled();

  unsigned long now = millis();
  if (mqttClient.connected() && (now - lastDiagPublishMs >= INTERVAL_DIAG_MS)) {
    lastDiagPublishMs = now;
    publishDiagnostics();
  }
}

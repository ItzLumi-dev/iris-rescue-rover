# Iris x Troublemaker — GARUDA Operation: IoT Rescue Bot

Sistem IoT Rescue Bot terintegrasi untuk **GARUDA Operation: IoT Rescue Bot Challenge** (Mata Kuliah *Internet of Things* `EEL11139`, Teknik Elektro UMRAH).

Menggabungkan:
- **Aplikasi Mobile Native Flutter (`Iris`)**: Cockpit landscape tanpa scroll (*Tactile Mecha-OS Light*) dengan D-Pad / Joystick 360°, kontrol lengan & capit (*hold-to-move*), Live Video Streaming **ESP32-CAM**, telemetri **MLX90614**, kontrol **Firebase MCC Checkpoint**, dan terminal MQTT.
- **Firmware ESP32 Dual-Core FreeRTOS (`troublemaker_2`)**: Core 0 menangani Wi-Fi (`WiFi.setSleep(false)`), MQTTS TLS, LWT, RTT Ping-Pong, & HTTP `PATCH` Firebase MCC; Core 1 menangani motor L298N, 2 servo (watchdog 700 ms), MLX90614 (I2C 100 kHz), RTC DS3231, OLED SSD1306, buzzer, dan MicroSD auto-increment (`/logN.csv`).
- **Firmware ESP32-CAM (`esp32_cam_garuda`)**: Mode Hybrid **AP+STA**, PSRAM 4 MB *double buffering* (VGA), HTTP MJPEG stream Port 81 (`/stream`), kontrol Flash LED & resolusi Port 80, serta *auto-publish* IP stream ke MQTT.

---

## Arsitektur 6 Subsistem Wajib GARUDA Operation

1. **Monitoring**: Sensor suhu inframerah `MLX90614` (suhu objek & ambient), status 4 modul (`MLX/RTC/SD/OLED`), dan Wi-Fi RSSI (dBm).
2. **Telemetry & Data Logger**: Pengiriman real-time via **EMQX Cloud** (`r81bc6e3.ala.asia-southeast1.emqxsl.com`, MQTTS `8883` ↔ WSS `8084`) + logging lokal ke **MicroSD** (`/log1.csv`, `/log2.csv`, ...) dengan timestamp **RTC DS3231** (NTP-synced).
3. **Remote Control**: Drive (`MAJU`, `MUNDUR`, `KIRI`, `KANAN`, `STOP`, `EMERGENCY_STOP`), PWM (`0–255`), serta Lengan & Capit (`CAPIT_NAIK`, `CAPIT_TURUN`, `CAPIT_BUKA`, `CAPIT_TUTUP`, `CAPIT_STOP`) dengan **Heartbeat 250 ms** & **Watchdog 700 ms** + **MQTT LWT Failsafe**.
4. **Video Streaming**: Live MJPEG dari **ESP32-CAM AI-Thinker** langsung di tengah cockpit (auto-detect URL via MQTT atau fallback Hotspot AP `http://192.168.4.1:81/stream`) lengkap dengan tombol Flash LED & ganti resolusi (`QVGA/VGA/SVGA`).
5. **Mission Notification (Firebase MCC)**: ESP32 mengirim HTTP `PATCH` ke `https://garudaoperationiot-default-rtdb.asia-southeast1.firebasedatabase.app/missions/<TEAM_ID>.json`:
   - Otomatis mengirim `{"hotspot":true}` saat `suhuObjek >= 40.0°C` (2× konfirmasi beruntun).
   - Dapat dipicu/dikonfirmasi dari panel **MCC Checkpoint** (`HOTSPOT`, `VICTIM`, `RESCUE`, `RESET`) di aplikasi Flutter melalui topik `troublemaker/robot/misi`.
6. **Power System & Failsafe**: Motor & servo otomatis berhenti saat Wi-Fi/MQTT putus, heartbeat > 700 ms, atau aplikasi masuk background.

---

## Pemetaan Topik MQTT (Sinkron Penuh)

| Arah | Topik | Payload |
| :--- | :--- | :--- |
| App → ESP32 | `troublemaker/robot/kendali` | `MAJU`, `MUNDUR`, `KIRI`, `KANAN`, `STOP`, `EMERGENCY_STOP`, `CAPIT_NAIK`, `CAPIT_TURUN`, `CAPIT_BUKA`, `CAPIT_TUTUP`, `CAPIT_STOP` |
| App → ESP32 | `troublemaker/robot/speed` | `"0"` – `"255"` (QoS 1, retained) |
| App → ESP32 | `troublemaker/robot/ping` | Timestamp epoch ms |
| App → ESP32 | `troublemaker/robot/misi` | `HOTSPOT`, `VICTIM`, `RESCUE`, `RESET` |
| ESP32 → App | `troublemaker/robot/suhu` | CSV: `obj,amb,rtc,file,kode,stMLX,stRTC,stSD,stOLED,rssi,mccH,mccV,mccR` (atau `E,...` saat error) |
| ESP32 → App | `troublemaker/robot/status` | `ONLINE` / `OFFLINE` (LWT retained) |
| ESP32 → App | `troublemaker/robot/pong` | Echo timestamp ping untuk RTT asli |
| ESP32 → App | `troublemaker/robot/misi/status` | `MCC:HOTSPOT=OK(200)`, dll. |
| CAM → App | `troublemaker/robot/cam_ip` | `http://<IP_STA>:81/stream` (retained) |

---

## Cara Menjalankan

### 1. Firmware ESP32 Utama (`troublemaker/troublemaker_2/`)
1. Buka `troublemaker_2.ino` di Arduino IDE.
2. Sesuaikan `WIFI_SSID`, `WIFI_PASS`, dan **`FIREBASE_TEAM_ID`** (mis. `"team01"`) di `konfigurasi.h`.
3. Upload ke board **ESP32 Dev Module**.

### 2. Firmware ESP32-CAM (`troublemaker/esp32_cam_garuda/`)
1. Buka `esp32_cam_garuda.ino` di Arduino IDE.
2. Pilih Board **AI Thinker ESP32-CAM**, **PSRAM: Enabled**, **Partition Scheme: Huge APP**.
3. Sesuaikan `STA_SSID` & `STA_PASS`, lalu upload.

### 3. Aplikasi Flutter (`Iris/stitch_esp32_robot_remote_ui/`)
```bash
flutter pub get
flutter run
# Atau build APK rilis:
flutter build apk --release
```

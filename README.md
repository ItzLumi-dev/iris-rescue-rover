# IRIS — IoT Search & Rescue Robot System

> **Live Web Control Station**: [https://itzlumi-dev.github.io/iris-rescue-rover/](https://itzlumi-dev.github.io/iris-rescue-rover/)

An integrated embedded-robotics and cross-platform telemetry system built for **GARUDA Operation**, combining an **ESP32** motor/actuator/sensor controller, a low-latency **ESP32-CAM** WebSocket FPV node, a **Flutter** remote-control client, and **Firebase Realtime Database** mission state synchronization.

---

## System Architecture

```text
+-----------------------+       WSS (8084) / MQTTS (8883)       +------------------------+
|   Flutter Client      | <-----------------------------------> |   EMQX Cloud Broker    |
|   (app/)              |                                       +-----------+------------+
+-----------+-----------+                                                   |
            |                                                               | MQTTS (TLS)
            | HTTP / WebSocket (Local LAN / mDNS)                           v
            v                                                   +-----------+------------+
+-----------+-----------+                                       |   ESP32 Controller     |
|   ESP32-CAM (cam/)    |                                       |   (robot_v2/)          |
|   http://iriscam.local|                                       |   L298N + 2x Servo +   |
+-----------------------+                                       |   MLX90614 + RTC + SD  |
                                                                +-----------+------------+
                                                                            |
                                                                            | HTTPS PATCH (TLS)
                                                                            v
                                                                +-----------+------------+
                                                                |   Firebase RTDB        |
                                                                |   (Hotspot Telemetry)  |
                                                                +------------------------+
```

---

## Repository Structure

| Path                                                     | Description                                                                                                                                                                                                   |
| :------------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [`robot_v2/`](robot_v2/robot_v2.ino)                    | Primary ESP32 firmware: L298N differential drive, 2-DOF gripper/arm servos, MLX90614 IR thermal sensing, DS3231 RTC, SSD1306 OLED telemetry, MicroSD logging, and Firebase RTDB hotspot reporting.            |
| [`cam/`](cam/cam.ino)                                   | ESP32-CAM (AI-Thinker) low-latency FPV firmware featuring triple-buffer PSRAM capture, binary WebSocket streaming (`/ws`), MJPEG fallback (`/video`), snapshot (`/snap`), and mDNS (`iriscam.local`). |
| [`app/`](app/pubspec.yaml)                              | Cross-platform Flutter remote-control dashboard (Android / Web / Desktop) with D-Pad, PWM speed control, gripper actuation, thermal monitoring, and terminal diagnostics.                                     |
| [`.github/workflows/`](.github/workflows/build_apk.yml) | GitHub Actions CI pipeline for automated release APK builds with repository secrets injection.                                                                                                                |

---

## Hardware Configuration (`robot_v2`)

### Pin Mapping (ESP32)

| Subsystem               | Signal / Function                  |           GPIO Pin           | Notes                                 |
| :---------------------- | :--------------------------------- | :--------------------------: | :------------------------------------ |
| **Drive (L298N)** | `ENA` / `ENB` (PWM)            |       `15` / `12`       | 1 kHz, 8-bit LEDC (`0–255`)        |
| **Drive (L298N)** | `IN1`, `IN2`, `IN3`, `IN4` | `2`, `4`, `16`, `17` | Differential drive direction control  |
| **Actuators**     | Arm Servo / Grip Servo             |       `14` / `27`       | 50 Hz PWM, 500–2400 µs              |
| **I2C Bus**       | `SDA` / `SCL`                  |       `21` / `22`       | 100 kHz SMBus clock                   |
| **OLED**          | SSD1306 `128x64`                 |         I2C `0x3C`         | Real-time status & thermal HUD        |
| **Thermal**       | MLX90614 IR Sensor                 |         I2C `0x5A`         | Object & ambient temperature          |
| **RTC**           | DS3231                             |         I2C `0x68`         | NTP sync (GMT+7) on `lostPower()`   |
| **Storage**       | MicroSD Card (`CS`)              |            `5`            | VSPI (`/LOG_0042.CSV`)              |
| **Indicator**     | Status LED                         |            `26`            | Blink on reconnect, solid when online |

---

## Communication & Control Protocol

### MQTT Topics (`robot_v2`)

| Direction           | Topic                                   | Payload Format                                                                                                                  |
| :------------------ | :-------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------ |
| **Subscribe** | `garuda/iot_iris_ab5c9/kendali`       | `MAJU`, `MUNDUR`, `KIRI`, `KANAN`, `STOP`, `CAPIT_NAIK`, `CAPIT_TURUN`, `CAPIT_BUKA`, `CAPIT_TUTUP`, `PING` |
| **Subscribe** | `garuda/iot_iris_ab5c9/kendali/speed` | ASCII integer `"0"` – `"255"` (validated digits-only)                                                                      |
| **Publish**   | `garuda/iot_iris_ab5c9/sensor/suhu`   | Object temperature in °C (e.g. `"32.5"`), 1 Hz interval                                                                      |
| **Publish**   | `garuda/iot_iris_ab5c9/status/diag`   | Hardware health string (e.g. `"SD:OK,RTC:OK"`), 5 s interval & on `PING`                                                    |

### Safety & Reliability Features

- **Heartbeat Watchdog (`6000 ms`)**: Automatically halts drive motors if no `PING` or control command is received within the timeout window, as well as on Wi-Fi/MQTT disconnection.
- **Firebase Thermal Trigger (`>= 40.0 °C`)**: Dispatches an HTTPS `PATCH` (`{"hotspot":true}`) to Firebase RTDB with an `8000 ms` timeout, automatic TLS heap fallback (temporarily yielding MQTTS TLS memory if heap is constrained), and hysteresis reset below `38.0 °C`.
- **Throttled SD Telemetry Logging**: Rate-limits high-frequency `SPEED` logs (`500 ms`) and `OVERHEAT` alerts (`5000 ms`) to prevent SD I/O blocking.

---

## Getting Started

### 1. Configure Secrets (Required)

All sensitive credentials are excluded from version control via `.gitignore`. Create local secret files from the provided templates before building:

- **Robot Firmware**: Copy `robot_v2/secrets.example.h` → `robot_v2/secrets.h`
- **Camera Firmware**: Copy `cam/secrets.example.h` → `cam/secrets.h`
- **Flutter App**: Copy `app/lib/constants/mqtt_secrets.example.dart` → `app/lib/constants/mqtt_secrets.dart`

### 2. Flash Firmware (Arduino IDE)

Install the required libraries via Library Manager:

- `PubSubClient`, `ESP32Servo`, `Adafruit MLX90614 Library`, `RTClib`, `Adafruit SSD1306`, `Adafruit GFX Library`
- Open `robot_v2/robot_v2.ino` (board: **ESP32 Dev Module**) and `cam/cam.ino` (board: **AI Thinker ESP32-CAM**, PSRAM enabled).

### 3. Run / Build Flutter App

```bash
cd app
flutter pub get
flutter run
```

### 4. CI/CD (GitHub Actions)

To enable automated APK builds on push, configure the following **Repository Secrets** in GitHub Settings:

- `MQTT_BROKER`
- `MQTT_USER`
- `MQTT_PASS`

---

## License
Copyright © 2026 **ItzLumi-dev**.  
Licensed under the [Apache License, Version 2.0](LICENSE).

<div align="center">

# IRIS — IoT Search & Rescue Robot System

**Integrated Embedded Robotics, Low-Latency FPV Vision & Cloud Telemetry for GARUDA Operation**

[![Live Web Station](https://img.shields.io/badge/Live_Control_Station-GitHub_Pages-004cca?style=for-the-badge&logo=githubpages&logoColor=white)](https://itzlumi-dev.github.io/iris-rescue-rover/)
[![ESP32](https://img.shields.io/badge/MCU-ESP32_%2B_ESP32--CAM-006a6a?style=for-the-badge&logo=espressif&logoColor=white)](#hardware-configuration)
[![Flutter](https://img.shields.io/badge/Client-Flutter_%2B_Web-02569B?style=for-the-badge&logo=flutter&logoColor=white)](#repository-structure)
[![MQTT](https://img.shields.io/badge/Broker-EMQX_TLS_(8883%2F8084)-6E2CF2?style=for-the-badge&logo=eclipse-mosquitto&logoColor=white)](#communication--control-protocol)
[![License](https://img.shields.io/badge/License-Apache_2.0-ad1220?style=for-the-badge)](LICENSE)

[Overview](#overview) •
[Architecture](#system-architecture) •
[Features](#key-engineering-features) •
[Hardware](#hardware-configuration) •
[Protocol](#communication--control-protocol) •
[Getting Started](#getting-started) •
[Team](#team--credits)

</div>

---

## Overview

**IRIS** is an end-to-end Internet of Things (IoT) search-and-rescue rover engineered for **GARUDA Operation (EEL11139 — Electrical Engineering, UMRAH)**. It unifies real-time remote locomotion, 2-DOF robotic arm manipulation, contactless infrared thermal hotspot detection, local MicroSD black-box logging, and standalone wireless FPV streaming into a single fault-tolerant platform.

---

## System Architecture

```mermaid
flowchart LR
    subgraph OP["Operator Layer"]
        direction TB
        APP(["Flutter App"])
        WEB(["Web Station"])
        FPV(["FPV Browser"])
    end

    subgraph CL["Cloud & Messaging"]
        direction TB
        EMQX(["EMQX Broker"])
        FB(["Firebase RTDB"])
    end

    subgraph HW["Rover Hardware"]
        direction TB
        ESP(["ESP32 Rover"])
        CAM(["ESP32-CAM"])
    end

    APP <-->|"WSS :8084"| EMQX
    WEB <-->|"WSS :8084"| EMQX
    EMQX <-->|"MQTTS :8883"| ESP
    ESP -->|"HTTPS PATCH"| FB
    FPV <-->|"WS / MJPEG"| CAM

    style OP fill:#f8fafc,stroke:#cbd5e1,color:#0f172a
    style CL fill:#f0fdfa,stroke:#99f6e4,color:#0f172a
    style HW fill:#eff6ff,stroke:#bfdbfe,color:#0f172a

    classDef client fill:#ffffff,stroke:#2563eb,color:#0f172a,stroke-width:1.5px;
    classDef cloud fill:#ffffff,stroke:#0d9488,color:#0f172a,stroke-width:1.5px;
    classDef node fill:#ffffff,stroke:#334155,color:#0f172a,stroke-width:1.5px;

    class APP,WEB,FPV client;
    class EMQX,FB cloud;
    class ESP,CAM node;
```

---

## Key Engineering Features

| Subsystem                                | Implementation Highlights                                                                                                                                                                                  |
| :--------------------------------------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Zero-Code Wi-Fi Provisioning**   | Built-in **WiFiManager** captive portals on both nodes (`IRIS-ROVER-AP` & `IRIS-CAM-AP`) allow instant hotspot switching without reflashing.                                                     |
| **Dual Fail-Safe Motion Control**  | `1500 ms` drive command timeout + `6000 ms` heartbeat watchdog automatically halt motors on signal loss, paired with `WiFi.setSleep(false)` for low latency.                                         |
| **Thermal Hotspot Alerting**       | `MLX90614` IR sensor triggers `HTTPS PATCH {"hotspot":true}` to Firebase RTDB at `≥ 40.0 °C` with automatic **TLS heap fallback** and `< 38.0 °C` hysteresis reset.                       |
| **Deterministic Black-Box Logger** | `MicroSD` (`VSPI`) auto-increments session files (`/LOG_0001.CSV`–`/LOG_9999.CSV`), calls `f.flush()` on every write, and stamps events in **ISO 8601** via `DS3231` + `NTP (WIB-7)`. |
| **Single-Port Async FPV Stream**   | `ESP32-CAM` serves UI, WebSocket binary frames (`/ws`), snapshots (`/snap`), and async MJPEG (`/video`) on port `80` with triple-buffer PSRAM and mDNS (`http://iriscam.local`).               |
| **Real-Time Operator Feedback**    | Live `ARM` & `GRIP` servo angles, 3-tier thermal badges, and top-of-screen mobile toast notifications when Firebase hotspot delivery is confirmed (`FB:1`).                                          |

---

## Repository Structure

```text
iris-rescue-rover/
├── robot_v2/                 # Main ESP32 rover firmware (L298N, Servos, MLX90614, RTC, SD, OLED)
│   ├── robot_v2.ino
│   └── secrets.example.h     # Template for MQTT & Firebase credentials
├── cam/                      # ESP32-CAM AI-Thinker FPV firmware (WS / MJPEG, WiFiManager, mDNS)
│   ├── cam.ino
│   └── secrets.example.h
├── web/                      # GitHub Pages Web Control Station + Judge Console Simulator (mcc.html)
│   ├── index.html
│   ├── app.js
│   └── mcc.html
├── app/                      # Cross-platform Flutter client (Android APK / Web / Desktop)
│   ├── lib/
│   └── pubspec.yaml
└── .github/workflows/        # CI/CD: Automated Android Release APK & GitHub Pages deployment
```

---

## Hardware Configuration

<details>
<summary><b>ESP32 Rover Pin Mapping (<code>robot_v2</code>) — Click to expand</b></summary>

| Subsystem               | Signal / Module                    |        GPIO / Address        | Notes                                                |
| :---------------------- | :--------------------------------- | :--------------------------: | :--------------------------------------------------- |
| **Drive (L298N)** | `ENA` / `ENB` (PWM)            |       `15` / `12`       | `1 kHz`, 8-bit LEDC (`0–255`), Ch `4` & `5` |
| **Drive (L298N)** | `IN1`, `IN2`, `IN3`, `IN4` | `2`, `4`, `16`, `17` | Differential drive direction control                 |
| **Actuators**     | Arm Servo / Grip Servo             |       `14` / `27`       | `50 Hz` PWM, `500–2400 µs`, `4°/tap`        |
| **I2C Bus**       | `SDA` / `SCL`                  |       `21` / `22`       | `100 kHz` shared sensor & display bus              |
| **Display**       | `SSD1306` OLED (`128×64`)     |         I2C `0x3C`         | Wi-Fi, MQTT, SD/RTC/MLX status & temp HUD            |
| **Thermal**       | `MLX90614` IR Sensor             |         I2C `0x5A`         | Contactless object temperature (`1 Hz`)            |
| **RTC**           | `DS3231`                         |         I2C `0x68`         | NTP WIB-7 auto-resync (`6h` interval)              |
| **Storage**       | MicroSD Card (`CS`)              |         `5` (VSPI)         | Auto-increment `/LOG_XXXX.CSV` + `flush()`       |
| **Indicator**     | Status LED                         |            `26`            | Solid when online, blink on reconnect                |

</details>

---

## Communication & Control Protocol

### MQTT Topics (`EMQX Cloud TLS`)

| Direction           | Topic                                   | Payload Format                                                                                                                                  |
| :------------------ | :-------------------------------------- | :---------------------------------------------------------------------------------------------------------------------------------------------- |
| **Subscribe** | `garuda/iot_iris_ab5c9/kendali`       | `MAJU`, `MUNDUR`, `KIRI`, `KANAN`, `STOP`, `CAPIT_NAIK`, `CAPIT_TURUN`, `CAPIT_BUKA`, `CAPIT_TUTUP`, `PING`, `WIFI_RESET` |
| **Subscribe** | `garuda/iot_iris_ab5c9/kendali/speed` | ASCII integer `"0"` – `"255"` (digits-only validated)                                                                                      |
| **Publish**   | `garuda/iot_iris_ab5c9/sensor/suhu`   | Object temperature in °C (e.g., `"32.5"`), `1 Hz` interval                                                                                 |
| **Publish**   | `garuda/iot_iris_ab5c9/status/diag`   | Diagnostics string: `SD:OK,RTC:OK,ARM:180,GRIP:180,FB:0`                                                                                      |

---

## Getting Started

### 1. Configure Local Secrets

Sensitive credentials are excluded via `.gitignore`. Copy the templates before building:

- **Rover Firmware:** `robot_v2/secrets.example.h` → `robot_v2/secrets.h`
- **Camera Firmware:** `cam/secrets.example.h` → `cam/secrets.h`
- **Flutter App:** `app/lib/constants/mqtt_secrets.example.dart` → `app/lib/constants/mqtt_secrets.dart`

### 2. Flash Firmware (Arduino IDE)

- **Rover (`robot_v2/robot_v2.ino`):** Select **ESP32 Dev Module**. Required libraries: `WiFiManager`, `PubSubClient`, `ESP32Servo`, `Adafruit MLX90614 Library`, `RTClib`, `Adafruit SSD1306`, `Adafruit GFX Library`.
- **Camera (`cam/cam.ino`):** Select **AI Thinker ESP32-CAM** with **PSRAM: Enabled**. Required library: `WiFiManager`.

### 3. Provision Wi-Fi via Captive Portal

1. Power on the Rover or Camera → connect your phone to **`IRIS-ROVER-AP`** or **`IRIS-CAM-AP`**.
2. Open **`192.168.4.1`** → **Configure WiFi** → select your hotspot and save.
3. Access the live camera stream at **`http://iriscam.local`** and control the rover from the **[Web Control Station](https://itzlumi-dev.github.io/iris-rescue-rover/)** or the Flutter APK.

---

## Team & Credits

**Team 08 — IRIS** · Program Studi Teknik Elektro, **Universitas Maritim Raja Ali Haji (UMRAH)**

| Member                          |      NIM      | Role                                                    |
| :------------------------------ | :------------: | :------------------------------------------------------ |
| **Irsyadul 'Ibad**        | `2401010084` | Embedded IoT, Firmware & Client Apps Lead               |
| **Deja Marojahan Sinaga** | `2401010040` | Hardware, Power & Mechatronics Lead                     |
| **Adekia Zazsyika**       | `2401010048` | System Validation, Cloud Telemetry & Documentation Lead |

---

<div align="center">
<sub>Copyright © 2026 <b>Team 08 — IRIS (ItzLumi-dev)</b> · Licensed under the <a href="LICENSE">Apache License 2.0</a></sub>
</div>

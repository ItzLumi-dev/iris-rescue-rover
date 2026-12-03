(() => {
  'use strict';

  const TOPICS = {
    control: 'garuda/iot_iris_ab5c9/kendali',
    speed: 'garuda/iot_iris_ab5c9/kendali/speed',
    temp: 'garuda/iot_iris_ab5c9/sensor/suhu',
    diag: 'garuda/iot_iris_ab5c9/status/diag',
  };

  const STORAGE_KEY = 'iris_web_config_v1';
  const defaultConfig = {
    broker: '',
    port: 8084,
    username: '',
    password: '',
    camHost: 'iriscam.local',
  };

  let config = loadConfig();
  let mqttClient = null;
  let pingTimer = null;
  let driveHeartbeatTimer = null;
  let activeDrive = 'STOP';
  let armAngle = 180;
  let gripAngle = 180;
  let tempDangerLimit = 40.0;
  let lastFbNotified = false;
  let toastTimer = null;
  const tempHistory = [];

  const el = {
    fbToast: document.getElementById('fb-toast'),
    fbToastTitle: document.getElementById('fb-toast-title'),
    fbToastSub: document.getElementById('fb-toast-sub'),
    fbToastClose: document.getElementById('fb-toast-close'),
    mqttDot: document.getElementById('mqtt-dot'),
    mqttText: document.getElementById('mqtt-status-text'),
    diagPill: document.getElementById('diag-pill'),
    statSd: document.getElementById('stat-sd'),
    statRtc: document.getElementById('stat-rtc'),
    activeDrivePill: document.getElementById('active-drive-pill'),
    tempDisplay: document.getElementById('temp-display'),
    tempBadge: document.getElementById('temp-badge'),
    tempLimitVal: document.getElementById('temp-limit-val'),
    btnEditTempLimit: document.getElementById('btn-edit-temp-limit'),
    lineLimit30: document.getElementById('line-limit-30'),
    labelLimit30: document.getElementById('label-limit-30'),
    lineLimit35: document.getElementById('line-limit-35'),
    labelLimit35: document.getElementById('label-limit-35'),
    lineLimitHot: document.getElementById('line-limit-hot'),
    labelLimitHot: document.getElementById('label-limit-hot'),
    firebaseStatus: document.getElementById('firebase-status'),
    sparkStroke: document.getElementById('sparkline-stroke'),
    sparkFill: document.getElementById('sparkline-fill'),
    pwmSlider: document.getElementById('pwm-slider'),
    pwmVal: document.getElementById('pwm-val'),
    terminalStream: document.getElementById('terminal-stream'),
    terminalBroker: document.getElementById('terminal-broker-label'),
    armAngleText: document.getElementById('arm-angle-text'),
    gripperStatus: document.getElementById('label-gripper-status'),
    dpadContainer: document.getElementById('dpad-container'),
    joystickContainer: document.getElementById('joystick-container'),
    joystickKnob: document.getElementById('joystick-knob'),
    btnSwitchDpad: document.getElementById('btn-switch-dpad'),
    btnSwitchJoystick: document.getElementById('btn-switch-joystick'),
    btnOpenCam: document.getElementById('btn-open-cam'),
    linkCamMini: document.getElementById('link-cam-mini'),
    modal: document.getElementById('settings-modal'),
    cfgBroker: document.getElementById('cfg-broker'),
    cfgPort: document.getElementById('cfg-port'),
    cfgCamHost: document.getElementById('cfg-cam-host'),
    cfgUser: document.getElementById('cfg-user'),
    cfgPass: document.getElementById('cfg-pass'),
  };

  function loadConfig() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      return raw ? { ...defaultConfig, ...JSON.parse(raw) } : { ...defaultConfig };
    } catch (_) {
      return { ...defaultConfig };
    }
  }

  function syncCamLinks() {
    const host = (config.camHost || 'iriscam.local').trim();
    const url = host.startsWith('http') ? host : `http://${host}`;
    el.btnOpenCam.href = url;
    el.linkCamMini.href = url;
    el.linkCamMini.textContent = `${host} ↗`;
  }

  function saveConfig(next) {
    config = next;
    localStorage.setItem(STORAGE_KEY, JSON.stringify(config));
    syncCamLinks();
  }

  function timeStr() {
    const d = new Date();
    return d.toTimeString().split(' ')[0] + '.' + String(d.getMilliseconds()).padStart(3, '0');
  }

  function appendLog(text, colorClass = 'text-inverse-on-surface') {
    const div = document.createElement('div');
    div.className = colorClass;
    div.textContent = `[${timeStr()}] ${text}`;
    el.terminalStream.appendChild(div);
    while (el.terminalStream.children.length > 60) {
      el.terminalStream.removeChild(el.terminalStream.firstChild);
    }
    el.terminalStream.scrollTop = el.terminalStream.scrollHeight;
  }

  function setMqttState(online, label, dotClass) {
    el.mqttText.textContent = label;
    el.mqttText.className = `font-label-sm text-label-sm font-bold ${online ? 'text-secondary' : 'text-tertiary'}`;
    el.mqttDot.className = `w-2 h-2 rounded-full ${dotClass}`;
  }

  function hideFirebaseToast() {
    if (!el.fbToast) return;
    el.fbToast.classList.add('-translate-y-28', 'opacity-0');
    el.fbToast.classList.remove('translate-y-0', 'opacity-100');
  }

  function showFirebaseToast(title, sub) {
    if (!el.fbToast) return;
    el.fbToastTitle.textContent = title;
    el.fbToastSub.textContent = sub;
    el.fbToast.classList.remove('-translate-y-28', 'opacity-0');
    el.fbToast.classList.add('translate-y-0', 'opacity-100');
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(hideFirebaseToast, 4200);
  }

  if (el.fbToastClose) {
    el.fbToastClose.addEventListener('click', hideFirebaseToast);
  }

  function updateThresholdLines(minT, span) {
    const mapY = (val) => Math.max(4, Math.min(40, 40 - ((val - minT) / span) * 34));
    const setLine = (lineEl, labelEl, val, txt) => {
      if (!lineEl || !labelEl) return;
      const y = mapY(val);
      lineEl.setAttribute('y1', y.toFixed(1));
      lineEl.setAttribute('y2', y.toFixed(1));
      labelEl.setAttribute('y', (y + 3).toFixed(1));
      if (txt) labelEl.textContent = txt;
    };
    setLine(el.lineLimit30, el.labelLimit30, 30.0, '30°');
    setLine(el.lineLimit35, el.labelLimit35, 35.0, '35°');
    setLine(el.lineLimitHot, el.labelLimitHot, tempDangerLimit, `${Math.round(tempDangerLimit)}°`);
  }

  function updateSparkline(temp) {
    if (typeof temp === 'number' && !Number.isNaN(temp)) {
      tempHistory.push(temp);
      if (tempHistory.length > 24) tempHistory.shift();
    }

    const series = tempHistory.length >= 2 ? tempHistory : [28.0, 28.0];
    const minT = Math.min(...series, 26) - 1.5;
    const maxT = Math.max(...series, tempDangerLimit + 3) + 1.5;
    const span = Math.max(5, maxT - minT);

    updateThresholdLines(minT, span);

    const pts = series.map((v, idx) => {
      const x = (idx / (series.length - 1)) * 200;
      const y = 40 - ((v - minT) / span) * 34;
      return `${x.toFixed(1)} ${y.toFixed(1)}`;
    });

    const d = `M ${pts.join(' L ')}`;
    el.sparkStroke.setAttribute('d', d);
    el.sparkFill.setAttribute('d', `${d} L 200 44 L 0 44 Z`);
  }

  function connectMqtt() {
    if (!config.broker) {
      setMqttState(false, 'SETUP', 'bg-tertiary');
      el.terminalBroker.textContent = 'BROKER: NOT CONFIGURED';
      appendLog('Klik ikon Settings di kanan atas untuk mengisi broker EMQX.', 'text-tertiary-fixed-dim');
      el.modal.showModal();
      return;
    }

    disconnectMqtt();
    setMqttState(false, 'CONNECTING', 'bg-primary animate-pulse');
    const url = `wss://${config.broker}:${config.port}/mqtt`;
    el.terminalBroker.textContent = `BROKER: ${config.broker}:${config.port} (WSS)`;
    appendLog(`CON > Connecting to ${url}...`, 'text-inverse-primary');

    mqttClient = mqtt.connect(url, {
      clientId: `iris_web_${Math.floor(Math.random() * 100000)}`,
      username: config.username,
      password: config.password,
      clean: true,
      reconnectPeriod: 3000,
      connectTimeout: 10000,
      will: { topic: TOPICS.control, payload: 'STOP', qos: 1, retain: false },
    });

    mqttClient.on('connect', () => {
      setMqttState(true, 'ONLINE', 'bg-secondary-fixed-dim animate-pulse');
      appendLog('CON > EMQX WSS Connected.', 'text-secondary-fixed-dim');
      mqttClient.subscribe([TOPICS.temp, TOPICS.diag], { qos: 1 });
      publishPwm(el.pwmSlider.value, true);
      startPing();
    });

    mqttClient.on('reconnect', () => setMqttState(false, 'RECONNECT', 'bg-primary animate-pulse'));
    mqttClient.on('close', () => {
      setMqttState(false, 'OFFLINE', 'bg-tertiary');
      stopPing();
    });
    mqttClient.on('error', (err) => appendLog(`ERR > ${err.message}`, 'text-tertiary-fixed-dim'));

    mqttClient.on('message', (topic, payload) => {
      const msg = payload.toString().trim();
      if (topic === TOPICS.temp) {
        const t = parseFloat(msg);
        if (!Number.isNaN(t)) {
          el.tempDisplay.textContent = t.toFixed(1);
          updateSparkline(t);
          if (t >= tempDangerLimit) {
            el.tempBadge.textContent = `HOTSPOT (≥ ${tempDangerLimit.toFixed(1)}°C)!`;
            el.tempBadge.className = 'px-space-sm py-0.5 rounded-full bg-error-container text-tertiary font-label-sm text-label-sm font-bold';
          } else if (t >= 35.0) {
            el.tempBadge.textContent = `Waspada (35-${tempDangerLimit.toFixed(1)}°C)`;
            el.tempBadge.className = 'px-space-sm py-0.5 rounded-full bg-[#FFECC8] text-[#B45309] font-label-sm text-label-sm font-bold';
          } else {
            el.tempBadge.textContent = 'Normal (< 35°C)';
            el.tempBadge.className = 'px-space-sm py-0.5 rounded-full bg-surface-container text-secondary font-label-sm text-label-sm font-bold';
          }
        }
      } else if (topic === TOPICS.diag) {
        const sdMatch = msg.match(/SD:(\w+)/);
        const rtcMatch = msg.match(/RTC:(\w+)/);
        const armMatch = msg.match(/ARM:(\d+)/);
        const gripMatch = msg.match(/GRIP:(\d+)/);
        const fbMatch = msg.match(/FB:(\d)/);
        const limMatch = msg.match(/LIM:(\d+(?:\.\d+)?)/);

        if (sdMatch) el.statSd.textContent = sdMatch[1];
        if (rtcMatch) el.statRtc.textContent = rtcMatch[1];
        el.diagPill.textContent = `SD:${sdMatch ? sdMatch[1] : '--'} | RTC:${rtcMatch ? rtcMatch[1] : '--'}`;

        if (armMatch) {
          armAngle = Number(armMatch[1]);
          el.armAngleText.textContent = `${armAngle}°`;
        }
        if (gripMatch) {
          gripAngle = Number(gripMatch[1]);
          el.gripperStatus.textContent = `${gripAngle}° · REAL`;
        }
        if (fbMatch) {
          const fbNow = fbMatch[1] === '1';
          el.firebaseStatus.textContent = fbNow ? 'TRIGGERED (≥ 40°C)' : 'STANDBY';
          el.firebaseStatus.className = `font-label-sm text-[10px] font-bold ${fbNow ? 'text-tertiary' : 'text-secondary'}`;
          if (fbNow && !lastFbNotified) {
            showFirebaseToast(
              'Hotspot Terkirim ke Firebase!',
              'ESP32 berhasil mengirim {"hotspot":true} ke RTDB.'
            );
            appendLog('FIREBASE > Hotspot {"hotspot":true} terkirim!', 'text-secondary-fixed-dim');
          }
          lastFbNotified = fbNow;
        }
        if (limMatch) {
          const parsedLim = parseFloat(limMatch[1]);
          if (!Number.isNaN(parsedLim) && parsedLim >= 25 && parsedLim <= 100) {
            tempDangerLimit = parsedLim;
            if (el.tempLimitVal) el.tempLimitVal.textContent = tempDangerLimit.toFixed(1);
            updateSparkline(null);
          }
        }
      }
    });
  }

  function disconnectMqtt() {
    stopPing();
    stopDriveHeartbeat();
    if (mqttClient) {
      mqttClient.end(true);
      mqttClient = null;
    }
    setMqttState(false, 'OFFLINE', 'bg-tertiary');
  }

  function stopDriveHeartbeat() {
    if (driveHeartbeatTimer) {
      clearInterval(driveHeartbeatTimer);
      driveHeartbeatTimer = null;
    }
  }

  function startDriveHeartbeat() {
    stopDriveHeartbeat();
    driveHeartbeatTimer = setInterval(() => {
      if (mqttClient && mqttClient.connected && activeDrive !== 'STOP') {
        mqttClient.publish(TOPICS.control, activeDrive, { qos: 0 });
      }
    }, 250);
  }

  function startPing() {
    stopPing();
    pingTimer = setInterval(() => {
      if (mqttClient && mqttClient.connected) {
        mqttClient.publish(TOPICS.control, 'PING', { qos: 0 });
      }
    }, 2000);
  }

  function stopPing() {
    if (pingTimer) {
      clearInterval(pingTimer);
      pingTimer = null;
    }
  }

  function publishControl(cmd) {
    if (!mqttClient || !mqttClient.connected) {
      appendLog(`WARN > ${cmd} gagal (MQTT offline)`, 'text-tertiary-fixed-dim');
      return;
    }
    mqttClient.publish(TOPICS.control, cmd, { qos: cmd === 'STOP' ? 1 : 0 });
    appendLog(`TX > ${TOPICS.control}: ${cmd}`, 'text-primary-fixed-dim');
  }

  function sendDrive(cmd) {
    if (activeDrive === cmd && cmd !== 'STOP') return;
    activeDrive = cmd;
    el.activeDrivePill.textContent = cmd === 'STOP' ? 'STANDBY' : cmd;
    publishControl(cmd);
    if (cmd === 'STOP') {
      stopDriveHeartbeat();
    } else {
      startDriveHeartbeat();
    }
  }

  function publishPwm(val, silent = false) {
    const pwm = Math.max(0, Math.min(255, Number(val) || 0));
    el.pwmSlider.value = pwm;
    el.pwmVal.textContent = String(pwm);
    if (mqttClient && mqttClient.connected) {
      mqttClient.publish(TOPICS.speed, String(pwm), { qos: 1, retain: true });
      if (!silent) appendLog(`TX > ${TOPICS.speed}: ${pwm}`, 'text-primary-fixed-dim');
    }
  }

  // Mode Switch: D-PAD / JOYSTICK 360
  function switchDriveMode(mode) {
    if (mode === 'DPAD') {
      el.dpadContainer.classList.remove('hidden');
      el.joystickContainer.classList.add('hidden');
      el.btnSwitchDpad.className = 'px-space-sm py-0.5 rounded-full bg-surface-container-lowest text-primary font-label-sm text-[11px] font-bold uppercase shadow-sm transition-all cursor-pointer';
      el.btnSwitchJoystick.className = 'px-space-sm py-0.5 rounded-full text-on-surface-variant hover:text-on-surface font-label-sm text-[11px] font-bold uppercase transition-all cursor-pointer';
    } else {
      el.dpadContainer.classList.add('hidden');
      el.joystickContainer.classList.remove('hidden');
      el.btnSwitchJoystick.className = 'px-space-sm py-0.5 rounded-full bg-surface-container-lowest text-primary font-label-sm text-[11px] font-bold uppercase shadow-sm transition-all cursor-pointer';
      el.btnSwitchDpad.className = 'px-space-sm py-0.5 rounded-full text-on-surface-variant hover:text-on-surface font-label-sm text-[11px] font-bold uppercase transition-all cursor-pointer';
    }
    sendDrive('STOP');
  }

  el.btnSwitchDpad.addEventListener('click', () => switchDriveMode('DPAD'));
  el.btnSwitchJoystick.addEventListener('click', () => switchDriveMode('JOYSTICK'));

  // D-Pad pointer events
  document.querySelectorAll('.dpad-btn').forEach((btn) => {
    const cmd = btn.dataset.cmd;
    if (cmd === 'STOP') {
      btn.addEventListener('click', () => sendDrive('STOP'));
      return;
    }
    btn.addEventListener('pointerdown', (e) => {
      e.preventDefault();
      sendDrive(cmd);
    });
    const release = () => {
      if (activeDrive === cmd) sendDrive('STOP');
    };
    btn.addEventListener('pointerup', release);
    btn.addEventListener('pointercancel', release);
    btn.addEventListener('pointerleave', release);
  });

  // Joystick 360 drag
  let joyDragging = false;
  const maxRadius = 86;

  function resetJoystick() {
    joyDragging = false;
    el.joystickKnob.style.transform = 'translate(0px, 0px)';
    if (activeDrive !== 'STOP') sendDrive('STOP');
  }

  function updateJoystick(clientX, clientY) {
    const rect = el.joystickContainer.getBoundingClientRect();
    const cx = rect.left + rect.width / 2;
    const cy = rect.top + rect.height / 2;
    let dx = clientX - cx;
    let dy = clientY - cy;
    const dist = Math.hypot(dx, dy);
    if (dist > maxRadius) {
      dx = (dx / dist) * maxRadius;
      dy = (dy / dist) * maxRadius;
    }
    el.joystickKnob.style.transform = `translate(${dx}px, ${dy}px)`;

    if (dist < 22) {
      if (activeDrive !== 'STOP') sendDrive('STOP');
      return;
    }
    const angle = (Math.atan2(dy, dx) * 180) / Math.PI;
    if (angle >= -135 && angle < -45) sendDrive('MAJU');
    else if (angle >= 45 && angle < 135) sendDrive('MUNDUR');
    else if (angle >= -45 && angle < 45) sendDrive('KANAN');
    else sendDrive('KIRI');
  }

  el.joystickKnob.addEventListener('pointerdown', (e) => {
    e.preventDefault();
    joyDragging = true;
    el.joystickKnob.setPointerCapture(e.pointerId);
  });
  el.joystickKnob.addEventListener('pointermove', (e) => {
    if (joyDragging) updateJoystick(e.clientX, e.clientY);
  });
  el.joystickKnob.addEventListener('pointerup', resetJoystick);
  el.joystickKnob.addEventListener('pointercancel', resetJoystick);
  document.getElementById('btn-recenter').addEventListener('click', resetJoystick);

  // Servo buttons (4 deg per tap, matching robot_v2)
  document.querySelectorAll('.servo-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const cmd = btn.dataset.servo;
      publishControl(cmd);
      if (cmd === 'CAPIT_NAIK') armAngle = Math.max(10, armAngle - 4);
      else if (cmd === 'CAPIT_TURUN') armAngle = Math.min(180, armAngle + 4);
      else if (cmd === 'CAPIT_BUKA') gripAngle = Math.min(180, gripAngle + 4);
      else if (cmd === 'CAPIT_TUTUP') gripAngle = Math.max(40, gripAngle - 4);
      el.armAngleText.textContent = `${armAngle}°`;
      el.gripperStatus.textContent = `${gripAngle}° · ${cmd.replace('CAPIT_', '')}`;
    });
  });

  // PWM Slider & Presets
  el.pwmSlider.addEventListener('input', (e) => {
    el.pwmVal.textContent = e.target.value;
  });
  el.pwmSlider.addEventListener('change', (e) => publishPwm(e.target.value));
  document.querySelectorAll('.pwm-preset').forEach((btn) => {
    btn.addEventListener('click', () => publishPwm(btn.dataset.pwm));
  });

  document.getElementById('btn-estop').addEventListener('click', () => sendDrive('STOP'));
  const btnWifiReset = document.getElementById('btn-wifi-reset');
  if (btnWifiReset) {
    btnWifiReset.addEventListener('click', () => {
      if (confirm('Reset WiFi ESP32 & buka portal AP IRIS-ROVER-AP (192.168.4.1)?')) {
        publishControl('WIFI_RESET');
      }
    });
  }
  document.getElementById('btn-clear-terminal').addEventListener('click', () => {
    el.terminalStream.innerHTML = '';
  });

  // Keyboard shortcuts
  const keyMap = {
    KeyW: 'MAJU', ArrowUp: 'MAJU',
    KeyS: 'MUNDUR', ArrowDown: 'MUNDUR',
    KeyA: 'KIRI', ArrowLeft: 'KIRI',
    KeyD: 'KANAN', ArrowRight: 'KANAN',
  };
  const servoKeyMap = {
    KeyQ: 'CAPIT_NAIK',
    KeyE: 'CAPIT_TURUN',
    KeyZ: 'CAPIT_BUKA',
    KeyC: 'CAPIT_TUTUP',
  };

  window.addEventListener('keydown', (e) => {
    if (el.modal.open || e.repeat) return;
    if (e.code === 'Space') {
      e.preventDefault();
      sendDrive('STOP');
    } else if (keyMap[e.code]) {
      e.preventDefault();
      sendDrive(keyMap[e.code]);
    } else if (servoKeyMap[e.code]) {
      e.preventDefault();
      document.querySelector(`[data-servo="${servoKeyMap[e.code]}"]`)?.click();
    }
  });

  window.addEventListener('keyup', (e) => {
    if (keyMap[e.code] && activeDrive === keyMap[e.code]) {
      sendDrive('STOP');
    }
  });

  // Settings Modal
  document.getElementById('btn-settings').addEventListener('click', () => {
    el.cfgBroker.value = config.broker;
    el.cfgPort.value = config.port;
    el.cfgCamHost.value = config.camHost;
    el.cfgUser.value = config.username;
    el.cfgPass.value = config.password;
    el.modal.showModal();
  });
  document.getElementById('btn-close-modal').addEventListener('click', () => el.modal.close());
  document.getElementById('btn-disconnect').addEventListener('click', () => {
    disconnectMqtt();
    el.modal.close();
  });
  document.getElementById('settings-form').addEventListener('submit', (e) => {
    e.preventDefault();
    saveConfig({
      broker: el.cfgBroker.value.trim(),
      port: Number(el.cfgPort.value) || 8084,
      camHost: el.cfgCamHost.value.trim() || 'iriscam.local',
      username: el.cfgUser.value.trim(),
      password: el.cfgPass.value,
    });
    el.modal.close();
    connectMqtt();
  });

  if (el.btnEditTempLimit) {
    el.btnEditTempLimit.addEventListener('click', () => {
      const raw = prompt('Masukkan batas suhu Hotspot Firebase (25.0 - 100.0 °C):', tempDangerLimit.toFixed(1));
      if (raw === null) return;
      const val = parseFloat(raw.trim().replace(',', '.'));
      if (Number.isNaN(val) || val < 25 || val > 100) {
        alert('Nilai harus antara 25.0 hingga 100.0 °C.');
        return;
      }
      tempDangerLimit = val;
      if (el.tempLimitVal) el.tempLimitVal.textContent = tempDangerLimit.toFixed(1);
      updateSparkline(null);
      publishControl(`TEMP_LIMIT:${tempDangerLimit.toFixed(1)}`);
    });
  }

  updateSparkline(null);
  syncCamLinks();
  connectMqtt();
})();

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
  let activeDrive = 'STOP';

  const el = {
    mqttDot: document.getElementById('mqttDot'),
    mqttText: document.getElementById('mqttText'),
    diagPill: document.getElementById('diagPill'),
    tempValue: document.getElementById('tempValue'),
    tempBadge: document.getElementById('tempBadge'),
    hotspotStatus: document.getElementById('hotspotStatus'),
    activeDriveLabel: document.getElementById('activeDriveLabel'),
    speedSlider: document.getElementById('speedSlider'),
    speedValue: document.getElementById('speedValue'),
    terminalLog: document.getElementById('terminalLog'),
    btnOpenCam: document.getElementById('btnOpenCam'),
    btnOpenCamCard: document.getElementById('btnOpenCamCard'),
    camHostText: document.getElementById('camHostText'),
    settingsModal: document.getElementById('settingsModal'),
    cfgBroker: document.getElementById('cfgBroker'),
    cfgPort: document.getElementById('cfgPort'),
    cfgCamHost: document.getElementById('cfgCamHost'),
    cfgUser: document.getElementById('cfgUser'),
    cfgPass: document.getElementById('cfgPass'),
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
    el.btnOpenCamCard.href = url;
    el.camHostText.textContent = host;
  }

  function saveConfig(next) {
    config = next;
    localStorage.setItem(STORAGE_KEY, JSON.stringify(config));
    syncCamLinks();
  }

  function addLog(msg, cls = 'log-sys') {
    const line = document.createElement('div');
    line.className = cls;
    const ts = new Date().toLocaleTimeString('en-GB', { hour12: false });
    line.textContent = `[${ts}] ${msg}`;
    el.terminalLog.appendChild(line);
    while (el.terminalLog.children.length > 60) {
      el.terminalLog.removeChild(el.terminalLog.firstChild);
    }
    el.terminalLog.scrollTop = el.terminalLog.scrollHeight;
  }

  function setMqttState(state, text) {
    el.mqttDot.className = `dot ${state}`;
    el.mqttText.textContent = text;
  }

  function connectMqtt() {
    if (!config.broker) {
      setMqttState('offline', 'MQTT: SET CREDENTIALS');
      addLog('Broker belum diatur. Klik Settings untuk mengisi kredensial EMQX.', 'log-err');
      el.settingsModal.showModal();
      return;
    }

    disconnectMqtt();
    setMqttState('connecting', 'MQTT: CONNECTING...');
    const url = `wss://${config.broker}:${config.port}/mqtt`;
    const clientId = `iris_web_${Math.floor(Math.random() * 100000)}`;
    addLog(`Connecting to ${url}...`);

    mqttClient = mqtt.connect(url, {
      clientId,
      username: config.username,
      password: config.password,
      clean: true,
      reconnectPeriod: 3000,
      connectTimeout: 10000,
      will: {
        topic: TOPICS.control,
        payload: 'STOP',
        qos: 1,
        retain: false,
      },
    });

    mqttClient.on('connect', () => {
      setMqttState('online', 'MQTT: ONLINE');
      addLog('Connected to EMQX Broker (WSS).', 'log-rx');
      mqttClient.subscribe([TOPICS.temp, TOPICS.diag], { qos: 1 });
      publishSpeed(el.speedSlider.value, true);
      startPing();
    });

    mqttClient.on('reconnect', () => setMqttState('connecting', 'MQTT: RECONNECTING...'));
    mqttClient.on('close', () => {
      setMqttState('offline', 'MQTT: OFFLINE');
      stopPing();
    });
    mqttClient.on('error', (err) => {
      addLog(`MQTT Error: ${err.message}`, 'log-err');
    });

    mqttClient.on('message', (topic, payload) => {
      const msg = payload.toString().trim();
      if (topic === TOPICS.temp) {
        const temp = parseFloat(msg);
        if (!Number.isNaN(temp)) {
          el.tempValue.textContent = `${temp.toFixed(1)} °C`;
          if (temp >= 40.0) {
            el.tempBadge.textContent = 'HOTSPOT!';
            el.tempBadge.className = 'badge danger';
            el.hotspotStatus.textContent = 'Firebase Trigger: >= 40.0 °C';
          } else {
            el.tempBadge.textContent = 'NORMAL';
            el.tempBadge.className = 'badge';
            el.hotspotStatus.textContent = 'Firebase Trigger: Standby';
          }
        }
      } else if (topic === TOPICS.diag) {
        el.diagPill.textContent = msg.replace(',', ' | ');
      }
    });
  }

  function disconnectMqtt() {
    stopPing();
    if (mqttClient) {
      mqttClient.end(true);
      mqttClient = null;
    }
    setMqttState('offline', 'MQTT: DISCONNECTED');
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
      addLog(`Cannot send ${cmd} (MQTT offline)`, 'log-err');
      return;
    }
    mqttClient.publish(TOPICS.control, cmd, { qos: cmd === 'STOP' ? 1 : 0 });
    addLog(`TX > ${cmd}`, 'log-tx');
  }

  function sendDrive(cmd) {
    if (activeDrive === cmd && cmd !== 'STOP') return;
    activeDrive = cmd;
    el.activeDriveLabel.textContent = cmd;
    document.querySelectorAll('.dpad-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.cmd === cmd && cmd !== 'STOP');
    });
    publishControl(cmd);
  }

  function publishSpeed(val, silent = false) {
    const pwm = Math.max(0, Math.min(255, Number(val) || 0));
    el.speedSlider.value = pwm;
    el.speedValue.textContent = `${pwm} / 255`;
    if (mqttClient && mqttClient.connected) {
      mqttClient.publish(TOPICS.speed, String(pwm), { qos: 1, retain: true });
      if (!silent) addLog(`TX > SPEED ${pwm}`, 'log-tx');
    }
  }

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

  document.querySelectorAll('.servo-btn').forEach((btn) => {
    btn.addEventListener('click', () => publishControl(btn.dataset.servo));
  });

  el.speedSlider.addEventListener('input', (e) => {
    el.speedValue.textContent = `${e.target.value} / 255`;
  });
  el.speedSlider.addEventListener('change', (e) => publishSpeed(e.target.value));
  document.querySelectorAll('[data-speed]').forEach((btn) => {
    btn.addEventListener('click', () => publishSpeed(btn.dataset.speed));
  });

  document.getElementById('btnEstop').addEventListener('click', () => sendDrive('STOP'));
  document.getElementById('btnClearLog').addEventListener('click', () => {
    el.terminalLog.innerHTML = '';
  });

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
    if (el.settingsModal.open || e.repeat) return;
    if (e.code === 'Space') {
      e.preventDefault();
      sendDrive('STOP');
    } else if (keyMap[e.code]) {
      e.preventDefault();
      sendDrive(keyMap[e.code]);
    } else if (servoKeyMap[e.code]) {
      e.preventDefault();
      publishControl(servoKeyMap[e.code]);
    }
  });

  window.addEventListener('keyup', (e) => {
    if (keyMap[e.code] && activeDrive === keyMap[e.code]) {
      sendDrive('STOP');
    }
  });

  document.getElementById('btnSettings').addEventListener('click', () => {
    el.cfgBroker.value = config.broker;
    el.cfgPort.value = config.port;
    el.cfgCamHost.value = config.camHost;
    el.cfgUser.value = config.username;
    el.cfgPass.value = config.password;
    el.settingsModal.showModal();
  });
  document.getElementById('btnCloseModal').addEventListener('click', () => el.settingsModal.close());
  document.getElementById('btnDisconnect').addEventListener('click', () => {
    disconnectMqtt();
    el.settingsModal.close();
  });
  document.getElementById('settingsForm').addEventListener('submit', (e) => {
    e.preventDefault();
    saveConfig({
      broker: el.cfgBroker.value.trim(),
      port: Number(el.cfgPort.value) || 8084,
      camHost: el.cfgCamHost.value.trim() || 'iriscam.local',
      username: el.cfgUser.value.trim(),
      password: el.cfgPass.value,
    });
    el.settingsModal.close();
    connectMqtt();
  });

  syncCamLinks();
  connectMqtt();
})();

#include "esp_camera.h"
#include <WiFi.h>
#include <WiFiManager.h>
#include <ESPmDNS.h>
#include "esp_wifi.h"
#include "esp_http_server.h"
#include "lwip/sockets.h"

// 1. PENGATURAN WI-FI & LINK DOMAIN LOKAL (mDNS)
#include "secrets.h"

// Nama link lokal (cukup buka: http://iriscam.local di browser)
const char *CAM_HOSTNAME = "iriscam";

// Opsional: Jika nanti ingin IP statis agar tidak berubah-ubah,
// hapus tanda komentar /* ... */ di bawah dan sesuaikan subnet router Anda.
/*
IPAddress local_IP(192, 168, 1, 50);
IPAddress gateway(192, 168, 1, 1);
IPAddress subnet(255, 255, 255, 0);
*/

// 2. PIN MAPPING BOARD ESP32-CAM AI-THINKER
#define CAM_PIN_PWDN 32
#define CAM_PIN_RESET -1
#define CAM_PIN_XCLK 0
#define CAM_PIN_SIOD 26
#define CAM_PIN_SIOC 27
#define CAM_PIN_D7 35
#define CAM_PIN_D6 34
#define CAM_PIN_D5 39
#define CAM_PIN_D4 36
#define CAM_PIN_D3 21
#define CAM_PIN_D2 19
#define CAM_PIN_D1 18
#define CAM_PIN_D0 5
#define CAM_PIN_VSYNC 25
#define CAM_PIN_HREF 23
#define CAM_PIN_PCLK 22
#define LED_FLASH_PIN 4
#define STATUS_LED_PIN 33  // LED merah kecil di belakang AI-Thinker (active LOW)

static const char *STREAM_BOUNDARY = "iriscamframe";
httpd_handle_t uiServer = NULL;
httpd_handle_t videoServer = NULL;
volatile bool streamActive = false;
volatile float statFps = 0.0f;
volatile float statKb = 0.0f;
bool psramActive = false;
IPAddress lastConnectedIp(0, 0, 0, 0);
bool wifiWasConnected = false;
unsigned long wifiLostSinceMs = 0;

// Pengunci 1 HP aktif (berbasis IP klien + timeout 3 detik)
struct in6_addr activeClientAddr;
bool hasActiveClient = false;
unsigned long lastClientSeenMs = 0;

// 3. HALAMAN WEB MINIMALIS UNTUK HP LANDSCAPE
static const char FPV_PAGE[] PROGMEM = R"rawliteral(
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">
<title>Iris Cam FPV</title>
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  body {
    background: #0b0e14; color: #f1f5f9;
    font-family: system-ui, -apple-system, sans-serif;
    height: 100vh; width: 100vw; overflow: hidden;
    display: flex; align-items: center; justify-content: center;
  }
  #viewer, #canvasView {
    width: 100%; height: 100%; object-fit: contain;
    background: #000; display: block;
  }
  #viewer { display: none; }
  .hud-top {
    position: fixed; top: 10px; left: 12px;
    background: rgba(15, 23, 42, 0.72); backdrop-filter: blur(4px);
    padding: 6px 12px; border-radius: 20px; font-size: 12px;
    display: flex; align-items: center; gap: 8px;
    border: 1px solid rgba(255,255,255,0.12);
  }
  .dot {
    width: 9px; height: 9px; border-radius: 50%; background: #22c55e;
  }
  .dot.off { background: #ef4444; }
  .hud-bar {
    position: fixed; bottom: 12px; left: 50%; transform: translateX(-50%);
    background: rgba(15, 23, 42, 0.78); backdrop-filter: blur(6px);
    padding: 8px 10px; border-radius: 14px;
    display: flex; flex-wrap: wrap; gap: 6px; justify-content: center;
    border: 1px solid rgba(255,255,255,0.14);
    max-width: 96vw;
  }
  button, select {
    background: #1e293b; color: #f8fafc;
    border: 1px solid #334155; border-radius: 8px;
    padding: 7px 11px; font-size: 12px; font-weight: 600;
    cursor: pointer;
  }
  button.on { background: #2563eb; border-color: #60a5fa; }
  button:active { transform: scale(0.96); }
  .hide { opacity: 0; pointer-events: none; transition: opacity 0.25s; }
  .toggle-hud {
    position: fixed; top: 10px; right: 12px; z-index: 20;
    background: rgba(15, 23, 42, 0.72);
  }
</style>
</head>
<body>
  <canvas id="canvasView"></canvas>
  <img id="viewer" alt="Memuat kamera...">

  <div class="hud-top" id="hudTop">
    <span class="dot" id="stDot"></span>
    <span id="stTxt">Menghubungkan...</span>
    <span id="stStat" style="color:#94a3b8;font-variant-numeric:tabular-nums;"></span>
  </div>

  <button class="toggle-hud" onclick="toggleHud()">Menu</button>

  <div class="hud-bar" id="hudBar">
    <select id="modeSel" onchange="switchMode(this.value)">
      <option value="pull4" selected>Mode: Turbo Router (4x Batch)</option>
      <option value="pull2">Mode: Smooth Pipeline (2x)</option>
      <option value="pull1">Mode: Strict 1-Frame (Direct)</option>
      <option value="mjpeg">Mode: MJPEG Stream (Native)</option>
    </select>
    <select id="resSel" onchange="sendCmd('res', this.value)">
      <option value="0" selected>Ngebut (QVGA 320x240)</option>
      <option value="1">Smooth (CIF 400x296)</option>
      <option value="2">Jelas (VGA 640x480)</option>
      <option value="3">Tajam (SVGA 800x600)</option>
    </select>
    <select id="qualSel" onchange="sendCmd('qual', this.value)">
      <option value="10">Kualitas: Tajam (10)</option>
      <option value="12" selected>Kualitas: Seimbang (12)</option>
      <option value="15">Kualitas: Lancar (15)</option>
      <option value="18">Kualitas: Ringan (18)</option>
      <option value="22">Kualitas: Super Ringan (22)</option>
    </select>
    <button id="btnRot" onclick="cycleRot()">Rotate 0°</button>
    <button id="btnFlip" onclick="tog('vflip', 'btnFlip')">Flip 180°</button>
    <button id="btnMir" onclick="tog('hmirror', 'btnMir')">Mirror</button>
    <button id="btnFlash" onclick="tog('flash', 'btnFlash')">Flash</button>
    <button onclick="resetWifi()">Ganti WiFi</button>
    <button onclick="goFull()">Fullscreen</button>
  </div>

<script>
  const canvas = document.getElementById('canvasView');
  const ctx = canvas.getContext('2d');
  const img = document.getElementById('viewer');
  const dot = document.getElementById('stDot');
  const txt = document.getElementById('stTxt');
  const statEl = document.getElementById('stStat');
  let videoHost = window.location.hostname;
  let camIp = '';
  let wsFailCount = 0;

  let state = { vflip: 0, hmirror: 0, flash: 0, rot: 0 };
  let activeMode = 'pull4';
  let ws = null;
  let retryTimer = null;
  let lastRssi = '--';
  let psramFlag = 1;
  let lastFrameAt = 0;
  let streamGen = 0;
  let pendingBlob = null;
  let isDecoding = false;

  function getStreamUrl() {
    return window.location.protocol + '//' + videoHost + ':81/video';
  }

  // Mode 1: Batch/Pipelined WebSocket Binary (minim tabrakan ACK di router/repeater)
  function startWsStream() {
    if (activeMode === 'mjpeg') return;
    streamGen++;
    const myGen = streamGen;
    pendingBlob = null;
    isDecoding = false;

    if (ws) {
      try { ws.onclose = null; ws.close(); } catch (_) {}
      ws = null;
    }
    dot.className = 'dot off';
    txt.textContent = 'Menghubungkan...';

    let frames = 0;
    let fpsStart = performance.now();
    let fpsShown = 0;
    let prevFrameAt = 0;
    let lastHudMs = 0;
    let isLiveUi = false;
    let lastSizeKb = 0;
    let latestDt = 0;
    let credits = 0;
    lastFrameAt = performance.now();

    async function pumpRender() {
      if (isDecoding) return;
      isDecoding = true;
      while (pendingBlob && myGen === streamGen && activeMode !== 'mjpeg') {
        const blob = pendingBlob;
        pendingBlob = null;
        try {
          const bmp = await createImageBitmap(blob);
          if (myGen !== streamGen || activeMode === 'mjpeg') {
            bmp.close();
            break;
          }
          if (canvas.width !== bmp.width || canvas.height !== bmp.height) {
            canvas.width = bmp.width;
            canvas.height = bmp.height;
          }
          ctx.drawImage(bmp, 0, 0);
          bmp.close();

          frames++;
          const now = performance.now();
          const elapsed = now - fpsStart;
          if (elapsed >= 1000) {
            fpsShown = (frames * 1000) / elapsed;
            frames = 0;
            fpsStart = now;
          }
          if (!isLiveUi) {
            dot.className = 'dot';
            txt.textContent = 'LIVE';
            isLiveUi = true;
          }
          if (now - lastHudMs >= 400) {
            lastHudMs = now;
            statEl.textContent = `| ${fpsShown.toFixed(1)} FPS | ${latestDt} ms | ${lastSizeKb.toFixed(1)} KB | ${lastRssi} dBm` + (psramFlag ? '' : ' | NO PSRAM!');
          }
        } catch (_) {}
      }
      isDecoding = false;
    }

    ws = new WebSocket('ws://' + videoHost + ':81/ws');
    ws.binaryType = 'blob';

    ws.onopen = () => {
      if (myGen !== streamGen || activeMode === 'mjpeg') { ws.close(); return; }
      wsFailCount = 0;
      prevFrameAt = 0;
      lastFrameAt = performance.now();
      if (activeMode === 'pull4') {
        credits = 4;
        ws.send('4');
      } else {
        credits = 1;
        ws.send('1');
        if (activeMode === 'pull2') {
          setTimeout(() => {
            if (myGen === streamGen && ws && ws.readyState === WebSocket.OPEN && activeMode === 'pull2') {
              credits++;
              ws.send('1');
            }
          }, 15);
        }
      }
    };

    ws.onmessage = (ev) => {
      if (myGen !== streamGen || activeMode === 'mjpeg') return;
      if (typeof ev.data === 'string') {
        try {
          const st = JSON.parse(ev.data);
          lastRssi = st.r;
          psramFlag = st.p;
        } catch (_) {}
        return;
      }

      const now = performance.now();
      lastFrameAt = now;
      latestDt = prevFrameAt ? Math.round(now - prevFrameAt) : 0;
      prevFrameAt = now;
      lastSizeKb = ev.data.size / 1024;
      credits--;

      if (ws && ws.readyState === WebSocket.OPEN) {
        if (activeMode === 'pull4') {
          if (credits <= 2) {
            credits += 4;
            ws.send('4');
          }
        } else {
          credits++;
          ws.send('1');
        }
      }

      pendingBlob = ev.data;
      if (!isDecoding) {
        pumpRender();
      }
    };

    ws.onerror = () => {
      if (myGen !== streamGen) return;
      dot.className = 'dot off';
      txt.textContent = 'Menyambung ulang...';
    };

    ws.onclose = () => {
      if (myGen !== streamGen || activeMode === 'mjpeg') return;
      wsFailCount++;
      if (wsFailCount >= 2 && camIp && videoHost !== camIp) {
        videoHost = camIp;
      }
      dot.className = 'dot off';
      txt.textContent = 'Terputus / Dipakai HP lain...';
      clearTimeout(retryTimer);
      retryTimer = setTimeout(startWsStream, 450);
    };
  }

  setInterval(() => {
    if (activeMode !== 'mjpeg' && ws) {
      const elapsed = performance.now() - lastFrameAt;
      if ((ws.readyState === WebSocket.OPEN && elapsed > 3000) ||
          (ws.readyState === WebSocket.CONNECTING && elapsed > 4000)) {
        ws.close();
      }
    }
  }, 1000);

  // Mode 2: MJPEG Stream klasik (decode native browser)
  function startMjpeg() {
    dot.className = 'dot off';
    txt.textContent = 'Menghubungkan MJPEG...';
    img.src = getStreamUrl() + '?t=' + Date.now();
  }

  img.onload = () => {
    if (activeMode !== 'mjpeg') return;
    dot.className = 'dot';
    txt.textContent = 'LIVE';
  };

  img.onerror = () => {
    if (activeMode !== 'mjpeg') return;
    dot.className = 'dot off';
    txt.textContent = 'Terputus / Dipakai HP lain...';
    clearTimeout(retryTimer);
    retryTimer = setTimeout(startMjpeg, 800);
  };

  function switchMode(m) {
    activeMode = m;
    clearTimeout(retryTimer);
    if (m !== 'mjpeg') {
      img.src = '';
      img.style.display = 'none';
      canvas.style.display = 'block';
      startWsStream();
    } else {
      streamGen++;
      pendingBlob = null;
      if (ws) {
        try { ws.onclose = null; ws.close(); } catch (_) {}
        ws = null;
      }
      canvas.style.display = 'none';
      img.style.display = 'block';
      startMjpeg();
    }
  }

  function fetchStats() {
    fetch('/stats', { cache: 'no-store' })
      .then(r => r.json())
      .then(d => {
        lastRssi = d.rssi;
        psramFlag = d.psram;
        if (d.ip) camIp = d.ip;
        if (activeMode === 'mjpeg') {
          statEl.textContent = `| ${d.fps.toFixed(1)} FPS | ${d.kb.toFixed(1)} KB | ${d.rssi} dBm` + (d.psram ? '' : ' | NO PSRAM!');
        }
      })
      .catch(() => {});
  }
  setInterval(() => { if (activeMode === 'mjpeg') fetchStats(); }, 4000);

  function sendCmd(k, v) {
    if (k === 'res' || k === 'qual' || k === 'vflip' || k === 'hmirror') {
      try { localStorage.setItem('iriscam_' + k, String(v)); } catch (_) {}
    }
    fetch('/cmd?var=' + k + '&val=' + v).catch(() => {});
  }

  function tog(key, btnId) {
    state[key] = state[key] ? 0 : 1;
    document.getElementById(btnId).classList.toggle('on', state[key] === 1);
    sendCmd(key, state[key]);
  }

  function applyRot() {
    const r = state.rot;
    const sideways = (r === 90 || r === 270);
    const w = sideways ? '100vh' : '100vw';
    const h = sideways ? '100vw' : '100vh';
    const t = r ? `rotate(${r}deg)` : 'none';
    [canvas, img].forEach((el) => {
      el.style.width = w;
      el.style.height = h;
      el.style.transform = t;
    });
    const btn = document.getElementById('btnRot');
    btn.textContent = `Rotate ${r}°`;
    btn.classList.toggle('on', r !== 0);
  }

  function cycleRot() {
    state.rot = (state.rot + 90) % 360;
    try { localStorage.setItem('iriscam_rot', String(state.rot)); } catch (_) {}
    applyRot();
  }

  function restorePrefs() {
    try {
      const r = localStorage.getItem('iriscam_res');
      const q = localStorage.getItem('iriscam_qual');
      const f = localStorage.getItem('iriscam_vflip');
      const m = localStorage.getItem('iriscam_hmirror');
      const rot = localStorage.getItem('iriscam_rot');
      if (r !== null && r !== '0') {
        document.getElementById('resSel').value = r;
        sendCmd('res', r);
      }
      if (q !== null && q !== '12') {
        document.getElementById('qualSel').value = q;
        sendCmd('qual', q);
      }
      if (f === '1') {
        state.vflip = 1;
        document.getElementById('btnFlip').classList.add('on');
        sendCmd('vflip', 1);
      }
      if (m === '1') {
        state.hmirror = 1;
        document.getElementById('btnMir').classList.add('on');
        sendCmd('hmirror', 1);
      }
      if (rot !== null) {
        const parsedRot = parseInt(rot, 10);
        if (parsedRot === 0 || parsedRot === 90 || parsedRot === 180 || parsedRot === 270) {
          state.rot = parsedRot;
          applyRot();
        }
      }
    } catch (_) {}
  }

  function resetWifi() {
    if (!confirm('Reset WiFi & buka portal AP IRIS-CAM-AP?')) return;
    fetch('/cmd?var=wifi_reset&val=1').catch(() => {});
    txt.textContent = 'Resetting WiFi... Konek ke AP: IRIS-CAM-AP';
  }

  function toggleHud() {
    document.getElementById('hudBar').classList.toggle('hide');
    document.getElementById('hudTop').classList.toggle('hide');
  }

  function goFull() {
    const el = document.documentElement;
    if (!document.fullscreenElement) {
      if (el.requestFullscreen) el.requestFullscreen();
      else if (el.webkitRequestFullscreen) el.webkitRequestFullscreen();
    } else {
      if (document.exitFullscreen) document.exitFullscreen();
    }
  }

  async function initConnection() {
    try {
      const ac = new AbortController();
      const t = setTimeout(() => ac.abort(), 500);
      const r = await fetch('/stats', { signal: ac.signal, cache: 'no-store' });
      clearTimeout(t);
      const d = await r.json();
      lastRssi = d.rssi;
      psramFlag = d.psram;
      if (d.ip) {
        camIp = d.ip;
        videoHost = d.ip;
      }
    } catch (_) {}
    startWsStream();
  }

  restorePrefs();
  initConnection();
</script>
</body>
</html>
)rawliteral";

// 4. OPTIMASI SOCKET TCP (LOW LATENCY & TIMEOUT CEPAT)
static esp_err_t onSocketOpen(httpd_handle_t hd, int sockfd) {
  int nodelay = 1;
  setsockopt(sockfd, IPPROTO_TCP, TCP_NODELAY, &nodelay, sizeof(nodelay));

  struct timeval tv;
  tv.tv_sec = 2;
  tv.tv_usec = 0;
  setsockopt(sockfd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
  return ESP_OK;
}

// 5. KUNCI 1 HP & HANDLER VIDEO (PORT 81)
static bool isAuthorizedClient(httpd_req_t *req) {
  int sockfd = httpd_req_to_sockfd(req);
  if (sockfd < 0) return false;

  struct sockaddr_in6 clientAddr;
  socklen_t addrLen = sizeof(clientAddr);
  if (getpeername(sockfd, (struct sockaddr *)&clientAddr, &addrLen) != 0) {
    return true;
  }

  unsigned long now = millis();
  if (!hasActiveClient || (now - lastClientSeenMs > 3000)) {
    activeClientAddr = clientAddr.sin6_addr;
    hasActiveClient = true;
    lastClientSeenMs = now;
    return true;
  }

  if (memcmp(&clientAddr.sin6_addr, &activeClientAddr, sizeof(struct in6_addr)) == 0) {
    lastClientSeenMs = now;
    return true;
  }
  return false;
}

// Mode 1A: WebSocket Binary 1-byte ACK (/ws) - tanpa overhead header HTTP
static esp_err_t wsHandler(httpd_req_t *req) {
  if (req->method == HTTP_GET) {
    if (!isAuthorizedClient(req)) {
      httpd_resp_set_status(req, "503 Service Unavailable");
      httpd_resp_send(req, "Kamera sedang dipakai oleh 1 HP.", HTTPD_RESP_USE_STRLEN);
      return ESP_FAIL;
    }
    return ESP_OK;
  }

  uint8_t rxBuf[16] = { 0 };
  httpd_ws_frame_t wsRx;
  memset(&wsRx, 0, sizeof(httpd_ws_frame_t));
  wsRx.payload = rxBuf;
  esp_err_t ret = httpd_ws_recv_frame(req, &wsRx, sizeof(rxBuf));
  if (ret != ESP_OK) {
    return ret;
  }
  if (wsRx.type == HTTPD_WS_TYPE_CLOSE) {
    return ESP_OK;
  }
  if (wsRx.type != HTTPD_WS_TYPE_TEXT && wsRx.type != HTTPD_WS_TYPE_BINARY) {
    return ESP_OK;
  }
  int batch = 1;
  if (wsRx.len > 0 && rxBuf[0] >= '1' && rxBuf[0] <= '8') {
    batch = rxBuf[0] - '0';
  }

  static uint32_t wsFrames = 0;
  static uint32_t wsBytes = 0;
  static unsigned long wsStatMs = 0;
  if (wsStatMs == 0) wsStatMs = millis();

  for (int i = 0; i < batch; i++) {
    lastClientSeenMs = millis();

    camera_fb_t *fb = esp_camera_fb_get();
    if (!fb) {
      ret = ESP_FAIL;
      break;
    }

    httpd_ws_frame_t wsTx;
    memset(&wsTx, 0, sizeof(httpd_ws_frame_t));
    wsTx.type = HTTPD_WS_TYPE_BINARY;
    wsTx.payload = fb->buf;
    wsTx.len = fb->len;

    ret = httpd_ws_send_frame(req, &wsTx);
    size_t frameLen = fb->len;
    esp_camera_fb_return(fb);

    if (ret != ESP_OK) {
      break;
    }

    wsFrames++;
    wsBytes += frameLen;
    unsigned long now = millis();
    if (now - wsStatMs >= 2000) {
      float sec = (now - wsStatMs) / 1000.0f;
      statFps = wsFrames / sec;
      statKb = (wsBytes / (float)wsFrames) / 1024.0f;
      int rssi = WiFi.RSSI();
      Serial.printf("[WS] %.1f FPS | %.1f KB/frame | RSSI: %d dBm\n",
                    statFps, statKb, rssi);

      // Kirim update RSSI & PSRAM lewat WebSocket yang sama (tanpa polling port 80)
      char stJson[48];
      int stLen = snprintf(stJson, sizeof(stJson), "{\"r\":%d,\"p\":%d}", rssi, psramActive ? 1 : 0);
      httpd_ws_frame_t stTx;
      memset(&stTx, 0, sizeof(httpd_ws_frame_t));
      stTx.type = HTTPD_WS_TYPE_TEXT;
      stTx.payload = (uint8_t *)stJson;
      stTx.len = stLen;
      ret = httpd_ws_send_frame(req, &stTx);

      wsFrames = 0;
      wsBytes = 0;
      wsStatMs = now;
      if (ret != ESP_OK) {
        break;
      }
    }
  }
  return ret;
}

// Mode 1B: Anti-Delay Pull (/snap) - cadangan HTTP
static esp_err_t snapHandler(httpd_req_t *req) {
  if (!isAuthorizedClient(req)) {
    httpd_resp_set_status(req, "503 Service Unavailable");
    httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
    httpd_resp_send(req, "Kamera sedang dipakai oleh 1 HP.", HTTPD_RESP_USE_STRLEN);
    return ESP_FAIL;
  }

  camera_fb_t *fb = esp_camera_fb_get();
  if (!fb) {
    httpd_resp_send_500(req);
    return ESP_FAIL;
  }

  size_t frameLen = fb->len;
  httpd_resp_set_type(req, "image/jpeg");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store, no-cache, must-revalidate");
  esp_err_t res = httpd_resp_send(req, (const char *)fb->buf, fb->len);
  esp_camera_fb_return(fb);

  static uint32_t pullFrames = 0;
  static uint32_t pullBytes = 0;
  static unsigned long pullStatMs = 0;
  if (pullStatMs == 0) pullStatMs = millis();
  pullFrames++;
  pullBytes += frameLen;
  unsigned long now = millis();
  if (now - pullStatMs >= 1500) {
    float sec = (now - pullStatMs) / 1000.0f;
    statFps = pullFrames / sec;
    statKb = (pullBytes / (float)pullFrames) / 1024.0f;
    Serial.printf("[PULL] %.1f FPS | %.1f KB/frame | RSSI: %d dBm\n",
                  statFps, statKb, WiFi.RSSI());
    pullFrames = 0;
    pullBytes = 0;
    pullStatMs = now;
  }
  return res;
}

// Mode 2: MJPEG Stream (/video)
static esp_err_t videoStreamHandler(httpd_req_t *req) {
  if (streamActive || !isAuthorizedClient(req)) {
    httpd_resp_set_status(req, "503 Service Unavailable");
    httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
    httpd_resp_send(req, "Kamera sedang dipakai oleh 1 HP.", HTTPD_RESP_USE_STRLEN);
    return ESP_FAIL;
  }
  streamActive = true;

  char contentType[64];
  snprintf(contentType, sizeof(contentType), "multipart/x-mixed-replace;boundary=%s", STREAM_BOUNDARY);
  httpd_resp_set_type(req, contentType);
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  httpd_resp_set_hdr(req, "X-Framerate", "60");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store, no-cache, must-revalidate");

  esp_err_t res = ESP_OK;
  char partHdr[96];
  uint32_t frameCount = 0;
  uint32_t totalBytes = 0;
  unsigned long lastStatMs = millis();

  while (true) {
    lastClientSeenMs = millis();
    camera_fb_t *fb = esp_camera_fb_get();
    if (!fb) {
      vTaskDelay(1);
      continue;
    }

    unsigned long txStart = millis();
    int hdrLen = snprintf(partHdr, sizeof(partHdr),
                          "\r\n--%s\r\nContent-Type: image/jpeg\r\nContent-Length: %u\r\n\r\n",
                          STREAM_BOUNDARY, (unsigned int)fb->len);

    res = httpd_resp_send_chunk(req, partHdr, hdrLen);
    if (res == ESP_OK) {
      res = httpd_resp_send_chunk(req, (const char *)fb->buf, fb->len);
    }

    size_t frameLen = fb->len;
    esp_camera_fb_return(fb);

    if (res != ESP_OK) {
      break;
    }

    // Jika jaringan/repeater padat (>90ms kirim 1 frame), beri jeda singkat agar buffer TCP tidak menumpuk
    if (millis() - txStart > 90) {
      vTaskDelay(pdMS_TO_TICKS(15));
    }

    frameCount++;
    totalBytes += frameLen;
    unsigned long now = millis();
    if (now - lastStatMs >= 1500) {
      float sec = (now - lastStatMs) / 1000.0f;
      statFps = frameCount / sec;
      statKb = (totalBytes / (float)frameCount) / 1024.0f;
      Serial.printf("[MJPEG] %.1f FPS | %.1f KB/frame | RSSI: %d dBm\n",
                    statFps, statKb, WiFi.RSSI());
      frameCount = 0;
      totalBytes = 0;
      lastStatMs = now;
    }
  }

  statFps = 0.0f;
  streamActive = false;
  return res;
}

// 6. HANDLER HALAMAN WEB & KONTROL KAMERA (PORT 80)
static esp_err_t indexHandler(httpd_req_t *req) {
  httpd_resp_set_type(req, "text/html");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  return httpd_resp_send(req, FPV_PAGE, HTTPD_RESP_USE_STRLEN);
}

static esp_err_t statsHandler(httpd_req_t *req) {
  char json[128];
  String ipStr = WiFi.localIP().toString();
  snprintf(json, sizeof(json), "{\"fps\":%.1f,\"kb\":%.1f,\"rssi\":%d,\"psram\":%d,\"ip\":\"%s\"}",
           statFps, statKb, WiFi.RSSI(), psramActive ? 1 : 0, ipStr.c_str());
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  return httpd_resp_send(req, json, HTTPD_RESP_USE_STRLEN);
}

static esp_err_t cmdHandler(httpd_req_t *req) {
  char query[64] = { 0 };
  char varName[16] = { 0 };
  char valStr[16] = { 0 };

  if (httpd_req_get_url_query_len(req) >= sizeof(query)) {
    httpd_resp_send_404(req);
    return ESP_FAIL;
  }

  if (httpd_req_get_url_query_str(req, query, sizeof(query)) == ESP_OK) {
    if (httpd_query_key_value(query, "var", varName, sizeof(varName)) == ESP_OK && httpd_query_key_value(query, "val", valStr, sizeof(valStr)) == ESP_OK) {

      int val = atoi(valStr);
      sensor_t *s = esp_camera_sensor_get();

      if (strcmp(varName, "wifi_reset") == 0 && val == 1) {
        httpd_resp_send(req, "OK", HTTPD_RESP_USE_STRLEN);
        Serial.println("[WIFI] Reset WiFiManager via Web -> Restarting...");
        WiFiManager wm;
        wm.resetSettings();
        delay(300);
        ESP.restart();
        return ESP_OK;
      } else if (strcmp(varName, "flash") == 0) {
        digitalWrite(LED_FLASH_PIN, val ? HIGH : LOW);
      } else if (s != NULL) {
        if (strcmp(varName, "vflip") == 0) {
          s->set_vflip(s, val ? 1 : 0);
        } else if (strcmp(varName, "hmirror") == 0) {
          s->set_hmirror(s, val ? 1 : 0);
        } else if (strcmp(varName, "qual") == 0) {
          if (val >= 10 && val <= 40) {
            s->set_quality(s, val);
          }
        } else if (strcmp(varName, "res") == 0) {
          if (val == 0) {
            s->set_framesize(s, FRAMESIZE_QVGA);
          } else if (val == 1) {
            s->set_framesize(s, FRAMESIZE_CIF);
          } else if (val == 2) {
            s->set_framesize(s, FRAMESIZE_VGA);
          } else if (val == 3) {
            s->set_framesize(s, FRAMESIZE_SVGA);
          }
        }
      }
      httpd_resp_send(req, "OK", HTTPD_RESP_USE_STRLEN);
      return ESP_OK;
    }
  }

  httpd_resp_send_404(req);
  return ESP_FAIL;
}

void startServers() {
  // Server UI & Kontrol di Port 80
  httpd_config_t uiCfg = HTTPD_DEFAULT_CONFIG();
  uiCfg.server_port = 80;
  uiCfg.ctrl_port = 32768;
  uiCfg.lru_purge_enable = true;
  uiCfg.open_fn = onSocketOpen;

  httpd_uri_t indexUri = { .uri = "/", .method = HTTP_GET, .handler = indexHandler, .user_ctx = NULL };
  httpd_uri_t cmdUri = { .uri = "/cmd", .method = HTTP_GET, .handler = cmdHandler, .user_ctx = NULL };
  httpd_uri_t statsUri = { .uri = "/stats", .method = HTTP_GET, .handler = statsHandler, .user_ctx = NULL };

  if (uiServer == NULL && httpd_start(&uiServer, &uiCfg) == ESP_OK) {
    httpd_register_uri_handler(uiServer, &indexUri);
    httpd_register_uri_handler(uiServer, &cmdUri);
    httpd_register_uri_handler(uiServer, &statsUri);
  }

  // Server Video Stream di Port 81 (prioritas lebih tinggi & stack lega)
  httpd_config_t vidCfg = HTTPD_DEFAULT_CONFIG();
  vidCfg.server_port = 81;
  vidCfg.ctrl_port = 32769;  // Harus berbeda dari uiServer
  vidCfg.task_priority = 6;
  vidCfg.stack_size = 8192;
  vidCfg.lru_purge_enable = true;
  vidCfg.open_fn = onSocketOpen;

  httpd_uri_t wsUri = {
    .uri = "/ws",
    .method = HTTP_GET,
    .handler = wsHandler,
    .user_ctx = NULL,
    .is_websocket = true,
    .handle_ws_control_frames = false,
    .supported_subprotocol = NULL
  };
  httpd_uri_t snapUri = { .uri = "/snap", .method = HTTP_GET, .handler = snapHandler, .user_ctx = NULL };
  httpd_uri_t vidUri = { .uri = "/video", .method = HTTP_GET, .handler = videoStreamHandler, .user_ctx = NULL };

  if (videoServer == NULL && httpd_start(&videoServer, &vidCfg) == ESP_OK) {
    httpd_register_uri_handler(videoServer, &wsUri);
    httpd_register_uri_handler(videoServer, &snapUri);
    httpd_register_uri_handler(videoServer, &vidUri);
  }
}

// 7. HELPER WI-FI & mDNS (SISTEM LINK TANPA IP)
void setStatusLed(bool on) {
  digitalWrite(STATUS_LED_PIN, on ? LOW : HIGH);
}

bool mdnsStarted = false;

void startMDNS() {
  if (mdnsStarted) {
    MDNS.end();
    mdnsStarted = false;
  }
  if (!MDNS.begin(CAM_HOSTNAME)) {
    Serial.println("PERINGATAN: Gagal memulai mDNS!");
    return;
  }
  mdnsStarted = true;
  MDNS.setInstanceName("Iris Robot ESP32-CAM");
  MDNS.addService("http", "tcp", 80);
  MDNS.addService("http", "tcp", 81);
  Serial.printf("Link mDNS aktif: http://%s.local\n", CAM_HOSTNAME);
}

void connectWiFiInitial() {
  WiFi.mode(WIFI_STA);
  WiFi.setHostname(CAM_HOSTNAME);
  WiFi.setSleep(false);
  WiFi.setAutoReconnect(true);

  WiFiManager wm;
  wm.setConnectTimeout(15);
  wm.setConfigPortalTimeout(180);

  Serial.println("[WIFI] Menjalankan WiFiManager (AP: IRIS-CAM-AP)...");
  if (!wm.autoConnect("IRIS-CAM-AP")) {
    Serial.println("[WIFI] Portal WiFiManager timeout -> Restart ESP32-CAM...");
    delay(500);
    ESP.restart();
  }

  // Nonaktifkan Wi-Fi power saving (daya TX dibiarkan default agar arus tetap stabil)
  esp_wifi_set_ps(WIFI_PS_NONE);
  lastConnectedIp = WiFi.localIP();
  wifiWasConnected = true;
  setStatusLed(true);
}

// 8. SETUP & LOOP
void setup() {
  Serial.begin(115200);
  Serial.println("\nMemulai Iris Robot ESP32-CAM...");

  pinMode(LED_FLASH_PIN, OUTPUT);
  digitalWrite(LED_FLASH_PIN, LOW);
  pinMode(STATUS_LED_PIN, OUTPUT);
  setStatusLed(false);

  // Tunggu tegangan stepdown 5V -> 3.3V stabil sebelum init kamera
  delay(250);

  camera_config_t cfg;
  cfg.ledc_channel = LEDC_CHANNEL_0;
  cfg.ledc_timer = LEDC_TIMER_0;
  cfg.pin_d0 = CAM_PIN_D0;
  cfg.pin_d1 = CAM_PIN_D1;
  cfg.pin_d2 = CAM_PIN_D2;
  cfg.pin_d3 = CAM_PIN_D3;
  cfg.pin_d4 = CAM_PIN_D4;
  cfg.pin_d5 = CAM_PIN_D5;
  cfg.pin_d6 = CAM_PIN_D6;
  cfg.pin_d7 = CAM_PIN_D7;
  cfg.pin_xclk = CAM_PIN_XCLK;
  cfg.pin_pclk = CAM_PIN_PCLK;
  cfg.pin_vsync = CAM_PIN_VSYNC;
  cfg.pin_href = CAM_PIN_HREF;
  cfg.pin_sccb_sda = CAM_PIN_SIOD;
  cfg.pin_sccb_scl = CAM_PIN_SIOC;
  cfg.pin_pwdn = CAM_PIN_PWDN;
  cfg.pin_reset = CAM_PIN_RESET;
  cfg.xclk_freq_hz = 20000000;
  cfg.pixel_format = PIXFORMAT_JPEG;
  cfg.frame_size = FRAMESIZE_SVGA;  // Alokasi buffer PSRAM cukup hingga SVGA

  if (psramFound()) {
    psramActive = true;
    cfg.jpeg_quality = 10;
    cfg.fb_count = 3;  // 3 buffer di PSRAM agar DMA & streaming 100% tanpa antre tunggu
    cfg.grab_mode = CAMERA_GRAB_LATEST;
    cfg.fb_location = CAMERA_FB_IN_PSRAM;
    Serial.println("PSRAM terdeteksi: Triple buffer + GRAB_LATEST aktif.");
  } else {
    psramActive = false;
    cfg.frame_size = FRAMESIZE_SVGA;
    cfg.jpeg_quality = 12;
    cfg.fb_count = 1;
    cfg.grab_mode = CAMERA_GRAB_WHEN_EMPTY;
    cfg.fb_location = CAMERA_FB_IN_DRAM;
    Serial.println("PERINGATAN: PSRAM tidak aktif! Cek menu Tools > PSRAM di Arduino IDE.");
  }

  esp_err_t err = ESP_FAIL;
  for (int attempt = 1; attempt <= 3; attempt++) {
    err = esp_camera_init(&cfg);
    if (err == ESP_OK) break;
    Serial.printf("Init kamera gagal percobaan %d (0x%x), mencoba ulang...\n", attempt, err);
    esp_camera_deinit();
    delay(400);
  }
  if (err != ESP_OK) {
    Serial.printf("Gagal inisialisasi kamera! Kode error: 0x%x. Restart...\n", err);
    for (int i = 0; i < 6; i++) {
      setStatusLed(i % 2 == 0);
      delay(150);
    }
    ESP.restart();
  }

  // Mulai di QVGA (320x240) & kualitas 12 agar langsung mulus + AGC tinggi di ruangan redup
  sensor_t *s = esp_camera_sensor_get();
  if (s != NULL) {
    s->set_framesize(s, FRAMESIZE_QVGA);
    s->set_quality(s, 12);
    s->set_gain_ctrl(s, 1);
    s->set_gainceiling(s, GAINCEILING_32X);
    s->set_exposure_ctrl(s, 1);
    s->set_aec2(s, 0);
    s->set_ae_level(s, 0);
  }

  connectWiFiInitial();
  startServers();
  startMDNS();

  Serial.println("\n=== KAMERA SIAP ===");
  Serial.printf("Buka link di browser: http://%s.local\n", CAM_HOSTNAME);
  Serial.print("IP saat ini (cadangan): http://");
  Serial.println(WiFi.localIP());
}

void loop() {
  if (Serial.available()) {
    String serCmd = Serial.readStringUntil('\n');
    serCmd.trim();
    if (serCmd == "WIFI_RESET") {
      Serial.println("[WIFI] Reset WiFiManager via Serial -> Restarting...");
      WiFiManager wm;
      wm.resetSettings();
      delay(300);
      ESP.restart();
    }
  }

  if (WiFi.status() != WL_CONNECTED) {
    if (wifiWasConnected) {
      wifiWasConnected = false;
      wifiLostSinceMs = millis();
      Serial.println("Wi-Fi terputus, mencoba menyambung ulang...");
    }

    // Kedipkan LED status merah selama koneksi terputus
    setStatusLed((millis() / 500) % 2 == 0);

    // Jika putus lebih dari 6 detik, paksa re-trigger koneksi Wi-Fi tersimpan
    if (millis() - wifiLostSinceMs > 6000) {
      wifiLostSinceMs = millis();
      WiFi.reconnect();
    }
    delay(500);
  } else {
    IPAddress currentIp = WiFi.localIP();
    if (!wifiWasConnected || currentIp != lastConnectedIp) {
      wifiWasConnected = true;
      lastConnectedIp = currentIp;
      esp_wifi_set_ps(WIFI_PS_NONE);
      startMDNS();
      setStatusLed(true);
      Serial.printf("Wi-Fi tersambung kembali! Link: http://%s.local | IP: %s\n",
                    CAM_HOSTNAME, currentIp.toString().c_str());
    }
    delay(3000);
  }
}
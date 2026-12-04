const express = require('express');

const router = express.Router();

const openApiSpec = {
  openapi: '3.0.3',
  info: {
    title: 'XP GasTech Hardware & Mobile API',
    version: '1.0.0',
    description:
      'Production API for XP Technology Smart Gas Meter IoT hardware, mobile app, and AI diagnostics.',
  },
  servers: [
    { url: 'https://api.xptechltd.com/api/v1', description: 'Production (v1)' },
    { url: 'https://api.xptechltd.com', description: 'Production (root alias)' },
  ],
  components: {
    securitySchemes: {
      BearerAuth: { type: 'http', scheme: 'bearer', bearerFormat: 'JWT' },
      DeviceKeyAuth: {
        type: 'apiKey',
        in: 'header',
        name: 'X-Device-Key',
        description: 'Generated via POST /meters/{id}/device-key in the mobile app or API.',
      },
    },
  },
  paths: {
    '/health': {
      get: { summary: 'API health & service flags', responses: { 200: { description: 'Healthy' } } },
    },
    '/auth/login': {
      post: { summary: 'Sign in with email/username + password', responses: { 200: { description: 'Access + refresh tokens' } } },
    },
    '/auth/signup': {
      post: { summary: 'Create account & send verification email', responses: { 201: { description: 'Account created' } } },
    },
    '/auth/refresh': {
      post: { summary: 'Rotate refresh token', responses: { 200: { description: 'New tokens' } } },
    },
    '/auth/logout-all': {
      post: { summary: 'Revoke all sessions for current user', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Revoked' } } },
    },
    '/meters': {
      get: { summary: 'List registered meters', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Meters array' } } },
      post: { summary: 'Register Bluetooth/IoT meter by MAC address', security: [{ BearerAuth: [] }], responses: { 201: { description: 'Meter registered' } } },
    },
    '/meters/{id}/device-key': {
      post: { summary: 'Generate or rotate X-Device-Key for direct Wi-Fi/ESP32 telemetry', security: [{ BearerAuth: [] }], responses: { 201: { description: 'Returns plaintext deviceKey once' } } },
    },
    '/devices/me': {
      get: { summary: 'Hardware self-check, calibration & pending command count', security: [{ DeviceKeyAuth: [] }], responses: { 200: { description: 'Device profile' } } },
    },
    '/devices/handshake': {
      post: { summary: 'Hardware boot sync (updates firmware/RSSI, returns calibration + pending commands)', security: [{ DeviceKeyAuth: [] }], responses: { 200: { description: 'Calibration + commands' } } },
    },
    '/devices/telemetry': {
      post: { summary: 'Ingest single or batched readings from hardware (auto leak/battery alerts + returns pending commands)', security: [{ DeviceKeyAuth: [] }], responses: { 201: { description: 'Ingested + pending commands' } } },
    },
    '/devices/events': {
      post: { summary: 'Report hardware diagnostic event (sensor_fault, calibrated, offline_sync, heartbeat)', security: [{ DeviceKeyAuth: [] }], responses: { 201: { description: 'Event logged' } } },
    },
    '/devices/commands/pending': {
      get: { summary: 'Poll and claim pending commands queued for this hardware unit', security: [{ DeviceKeyAuth: [] }], responses: { 200: { description: 'Commands array' } } },
    },
    '/devices/commands/{commandId}/ack': {
      post: { summary: 'Acknowledge command execution (acked | failed)', security: [{ DeviceKeyAuth: [] }], responses: { 200: { description: 'Updated command' } } },
    },
    '/devices/{id}/diagnostics': {
      get: { summary: 'Mobile app: read meter health, latest readings, and recent events', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Diagnostics snapshot' } } },
    },
    '/devices/{id}/calibration': {
      patch: { summary: 'Mobile app: update tareOffsetKg, calibrationFactor, cylinderSizeKg', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Updated meter' } } },
    },
    '/devices/{id}/commands': {
      get: { summary: 'Mobile app: list recent commands sent to hardware', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Commands list' } } },
      post: { summary: 'Mobile app: queue command for hardware (CALIBRATE_EMPTY, TARE, SET_EMPTY, REBOOT, PING, SET_INTERVAL)', security: [{ BearerAuth: [] }], responses: { 201: { description: 'Queued command' } } },
    },
    '/admin/meters': {
      get: { summary: 'Admin: list all fleet meters with latest telemetry & key status', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Meters list' } } },
      post: { summary: 'Admin: provision a meter for a user and optionally issue X-Device-Key', security: [{ BearerAuth: [] }], responses: { 201: { description: 'Provisioned meter + deviceKey' } } },
    },
    '/admin/meters/{id}/device-key': {
      post: { summary: 'Admin: generate or rotate hardware X-Device-Key for any meter', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Returns plaintext deviceKey once' } } },
      delete: { summary: 'Admin: revoke hardware X-Device-Key', security: [{ BearerAuth: [] }], responses: { 200: { description: 'Revoked' } } },
    },
    '/admin/meters/{id}/commands': {
      post: { summary: 'Admin: queue remote command for hardware unit', security: [{ BearerAuth: [] }], responses: { 201: { description: 'Queued command' } } },
    },
    '/assistant/chat': {
      post: { summary: 'Pip AI assistant (Bearer token unlocks Gemini + live meter diagnostics)', responses: { 200: { description: 'AI reply + resources' } } },
    },
  },
};

router.get('/', (req, res) => {
  const acceptsHtml = req.accepts(['html', 'json']) === 'html';
  if (!acceptsHtml) {
    return res.json({
      ok: true,
      service: 'xp-gastech-api',
      apiVersion: 'v1',
      docs: '/docs',
      openapi: '/api/v1/openapi.json',
      health: '/api/v1/health',
    });
  }
  return res.type('html').send(`<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>XP GasTech API &amp; IoT Key Portal</title>
  <style>
    :root { --navy:#071426; --blue:#0d47a1; --sky:#0284c7; --bg:#f8fafc; --ink:#0f172a; --muted:#475569; --line:#e2e8f0; --ok:#059669; --err:#dc2626; }
    * { box-sizing:border-box; }
    body { margin:0; font-family:Inter,system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--ink); line-height:1.5; }
    header { background:linear-gradient(135deg,var(--navy),var(--blue)); color:#fff; padding:28px 20px; }
    .wrap { max-width:960px; margin:0 auto; }
    h1 { margin:0 0 6px; font-size:24px; letter-spacing:-0.4px; }
    header p { margin:0; color:#cbd5e1; font-size:14px; }
    header nav { margin-top:14px; display:flex; gap:14px; flex-wrap:wrap; font-size:13px; }
    header nav a { color:#93c5fd; text-decoration:none; font-weight:600; }
    header nav a:hover { text-decoration:underline; }
    main { max-width:960px; margin:24px auto 56px; padding:0 16px; display:grid; gap:18px; }
    .card { background:#fff; border:1px solid var(--line); border-radius:14px; padding:20px; box-shadow:0 1px 2px rgba(15,23,42,.04); }
    h2 { margin:0 0 12px; font-size:17px; color:var(--navy); }
    .row { display:flex; gap:10px; flex-wrap:wrap; align-items:center; }
    .grid { display:grid; grid-template-columns:repeat(auto-fit,minmax(180px,1fr)); gap:10px; }
    label { display:block; font-size:12px; font-weight:600; color:var(--muted); margin-bottom:4px; }
    input { width:100%; padding:10px 12px; border:1px solid #cbd5e1; border-radius:8px; font-size:14px; }
    button { cursor:pointer; border:0; border-radius:8px; padding:10px 14px; font-size:13.5px; font-weight:600; background:var(--blue); color:#fff; }
    button:disabled { opacity:.55; cursor:not-allowed; }
    button.sec { background:#e2e8f0; color:var(--ink); }
    button.danger { background:#fee2e2; color:var(--err); }
    .pill { display:inline-block; padding:3px 9px; border-radius:999px; font-size:11.5px; font-weight:700; }
    .pill.ok { background:#ecfdf5; color:var(--ok); }
    .pill.off { background:#f1f5f9; color:var(--muted); }
    .meter-item { border:1px solid var(--line); border-radius:10px; padding:14px; display:flex; justify-content:space-between; align-items:center; gap:12px; flex-wrap:wrap; }
    pre { background:#0b1220; color:#e2e8f0; padding:14px; border-radius:10px; overflow-x:auto; white-space:pre-wrap; word-break:break-all; font-size:12px; margin:8px 0 0; }
    .msg { font-size:13px; margin-top:8px; }
    .msg.err { color:var(--err); }
    .msg.ok { color:var(--ok); }
    .hidden { display:none; }
  </style>
</head>
<body>
  <header>
    <div class="wrap">
      <h1>XP GasTech API &amp; IoT Key Portal</h1>
      <p>Sign in with your XP GasTech account to register meters and generate <code>X-Device-Key</code> hardware tokens.</p>
      <nav>
        <a href="/docs">Developer &amp; Hardware Docs</a>
        <a href="/api/v1/openapi.json">OpenAPI JSON</a>
        <a href="/api/v1/health">API Health</a>
      </nav>
    </div>
  </header>

  <main>
    <section id="login-card" class="card">
      <h2>1. Sign In</h2>
      <form id="login-form" class="grid">
        <div>
          <label for="identifier">Email or Username</label>
          <input id="identifier" type="text" required placeholder="you@example.com" />
        </div>
        <div>
          <label for="password">Password</label>
          <input id="password" type="password" required placeholder="••••••••" />
        </div>
        <div style="display:flex;align-items:flex-end;">
          <button id="btn-login" type="submit" style="width:100%;">Sign In</button>
        </div>
      </form>
      <div id="login-msg" class="msg"></div>
    </section>

    <section id="portal-section" class="hidden" style="display:grid;gap:18px;">
      <div class="card row" style="justify-content:space-between;">
        <div>
          <strong id="user-label">Signed in</strong>
          <div style="font-size:12.5px;color:var(--muted);">Endpoint: <code>https://api.xptechltd.com/api/v1/devices/telemetry</code></div>
        </div>
        <div class="row">
          <button id="btn-refresh" class="sec" type="button">Refresh Meters</button>
          <button id="btn-logout" class="sec" type="button">Sign Out</button>
        </div>
      </div>

      <div class="card">
        <h2>Register Meter</h2>
        <form id="register-form" class="grid">
          <div>
            <label for="mac">Device MAC Address</label>
            <div class="row" style="flex-wrap:nowrap;">
              <input id="mac" type="text" required placeholder="98:D3:31:AA:BB:CC" />
              <button id="btn-gen-mac" class="sec" type="button" style="white-space:nowrap;">Random</button>
            </div>
          </div>
          <div>
            <label for="label">Meter Label</label>
            <input id="label" type="text" value="XP Smart Meter" />
          </div>
          <div>
            <label for="size">Cylinder Size (kg)</label>
            <input id="size" type="number" step="0.5" min="0.5" max="200" value="12.5" />
          </div>
          <div style="display:flex;align-items:flex-end;">
            <button id="btn-register" type="submit" style="width:100%;">Register Meter</button>
          </div>
        </form>
        <div id="register-msg" class="msg"></div>
      </div>

      <div class="card">
        <h2>Your Meters &amp; Hardware Keys</h2>
        <div id="meters-list" style="display:grid;gap:10px;"></div>
      </div>

      <div id="key-result-card" class="card hidden">
        <h2>Generated X-Device-Key (Shown Once)</h2>
        <div class="row">
          <input id="key-value" readonly style="font-family:monospace;flex:1;min-width:200px;" />
          <button id="btn-copy-key" type="button">Copy Key</button>
          <button id="btn-download-h" class="sec" type="button">Download .h</button>
        </div>
        <pre id="key-firmware"></pre>
      </div>
    </section>
  </main>

  <script>
    const TOKEN_KEY = 'xp_api_portal_token';
    let token = sessionStorage.getItem(TOKEN_KEY) || '';
    let lastKeyData = null;

    const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
    const setMsg = (id, text, isErr) => {
      const el = document.getElementById(id);
      el.textContent = text || '';
      el.className = 'msg ' + (text ? (isErr ? 'err' : 'ok') : '');
    };

    async function api(path, opts = {}) {
      const headers = { 'Content-Type': 'application/json', ...(opts.headers || {}) };
      if (token) headers.Authorization = 'Bearer ' + token;
      const res = await fetch('/api/v1' + path, { ...opts, headers });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(data.error || ('Request failed (' + res.status + ')'));
      return data;
    }

    function syncAuthUi(user) {
      const loggedIn = Boolean(token);
      document.getElementById('login-card').classList.toggle('hidden', loggedIn);
      document.getElementById('portal-section').classList.toggle('hidden', !loggedIn);
      if (user) {
        document.getElementById('user-label').textContent = 'Signed in as ' + (user.email || user.username || 'User');
      }
    }

    async function loadMeters() {
      const list = document.getElementById('meters-list');
      list.innerHTML = '<div style="color:var(--muted);font-size:13px;">Loading meters...</div>';
      try {
        const { meters } = await api('/meters');
        if (!meters || meters.length === 0) {
          list.innerHTML = '<div style="color:var(--muted);font-size:13px;">No meters registered yet. Add one above to generate an X-Device-Key.</div>';
          return;
        }
        list.innerHTML = '';
        meters.forEach((m) => {
          const row = document.createElement('div');
          row.className = 'meter-item';
          row.innerHTML = \`
            <div>
              <strong>\${esc(m.label || 'XP Smart Meter')}</strong>
              <span class="pill \${m.hasDeviceKey ? 'ok' : 'off'}">\${m.hasDeviceKey ? 'Key Active' : 'No Key'}</span>
              <div style="font-size:12.5px;color:var(--muted);margin-top:2px;">
                MAC: <code>\${esc(m.btAddress)}</code> · \${m.cylinderSizeKg ? esc(m.cylinderSizeKg) + ' kg' : '12.5 kg'}
              </div>
            </div>
            <div class="row">
              <button type="button" class="btn-gen">\${m.hasDeviceKey ? 'Rotate Key' : 'Generate Key'}</button>
              \${m.hasDeviceKey ? '<button type="button" class="danger btn-rev">Revoke</button>' : ''}
            </div>
          \`;
          row.querySelector('.btn-gen').addEventListener('click', async (e) => {
            if (m.hasDeviceKey && !confirm('Rotate X-Device-Key for ' + m.btAddress + '? The previous key will stop working immediately.')) return;
            const btn = e.currentTarget;
            btn.disabled = true;
            btn.textContent = 'Generating...';
            try {
              const res = await api('/meters/' + m.id + '/device-key', { method: 'POST' });
              showGeneratedKey(res, m);
              await loadMeters();
            } catch (err) {
              alert('Key generation failed: ' + err.message);
            } finally {
              btn.disabled = false;
            }
          });
          row.querySelector('.btn-rev')?.addEventListener('click', async (e) => {
            if (!confirm('Revoke X-Device-Key for ' + m.btAddress + '?')) return;
            const btn = e.currentTarget;
            btn.disabled = true;
            btn.textContent = 'Revoking...';
            try {
              await api('/meters/' + m.id + '/device-key', { method: 'DELETE' });
              document.getElementById('key-result-card').classList.add('hidden');
              await loadMeters();
            } catch (err) {
              alert('Revoke failed: ' + err.message);
            } finally {
              btn.disabled = false;
            }
          });
          list.appendChild(row);
        });
      } catch (err) {
        list.innerHTML = '<div class="msg err">' + esc(err.message) + '</div>';
      }
    }

    function showGeneratedKey(res, meter) {
      const mac = res.btAddress || meter.btAddress || '';
      const cfg = \`#pragma once
const char API_HOST[]   = "api.xptechltd.com";
const uint16_t API_PORT = 443;
const char API_PATH[]   = "/api/v1/devices/telemetry";
const char API_TOKEN[]  = "\${res.deviceKey}";
const char DEVICE_MAC[] = "\${mac}";\`;
      lastKeyData = { deviceKey: res.deviceKey, mac, cfg };
      document.getElementById('key-value').value = res.deviceKey;
      document.getElementById('key-firmware').textContent = cfg;
      document.getElementById('key-result-card').classList.remove('hidden');
    }

    document.getElementById('login-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const btn = document.getElementById('btn-login');
      btn.disabled = true;
      btn.textContent = 'Signing in...';
      setMsg('login-msg', '');
      try {
        const identifier = document.getElementById('identifier').value.trim();
        const password = document.getElementById('password').value;
        const data = await api('/auth/login', {
          method: 'POST',
          body: JSON.stringify({ identifier, password }),
        });
        token = data.token;
        sessionStorage.setItem(TOKEN_KEY, token);
        syncAuthUi(data.user);
        await loadMeters();
      } catch (err) {
        setMsg('login-msg', err.message, true);
      } finally {
        btn.disabled = false;
        btn.textContent = 'Sign In';
      }
    });

    document.getElementById('register-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const btn = document.getElementById('btn-register');
      btn.disabled = true;
      btn.textContent = 'Registering...';
      setMsg('register-msg', '');
      try {
        await api('/meters', {
          method: 'POST',
          body: JSON.stringify({
            btAddress: document.getElementById('mac').value.trim(),
            label: document.getElementById('label').value.trim(),
            cylinderSizeKg: Number(document.getElementById('size').value) || 12.5,
          }),
        });
        document.getElementById('mac').value = '';
        setMsg('register-msg', 'Meter registered', false);
        await loadMeters();
      } catch (err) {
        setMsg('register-msg', err.message, true);
      } finally {
        btn.disabled = false;
        btn.textContent = 'Register Meter';
      }
    });

    document.getElementById('btn-gen-mac').addEventListener('click', () => {
      const hex = () => Math.floor(Math.random() * 256).toString(16).toUpperCase().padStart(2, '0');
      document.getElementById('mac').value = ['98','D3','31', hex(), hex(), hex()].join(':');
    });

    document.getElementById('btn-copy-key').addEventListener('click', async () => {
      if (!lastKeyData) return;
      await navigator.clipboard.writeText(lastKeyData.deviceKey);
      document.getElementById('btn-copy-key').textContent = 'Copied!';
      setTimeout(() => { document.getElementById('btn-copy-key').textContent = 'Copy Key'; }, 1500);
    });

    document.getElementById('btn-download-h').addEventListener('click', () => {
      if (!lastKeyData) return;
      const slug = (lastKeyData.mac || 'meter').replace(/[^a-zA-Z0-9]+/g, '_');
      const blob = new Blob([lastKeyData.cfg], { type: 'text/plain;charset=utf-8' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = 'xp_device_config_' + slug + '.h';
      document.body.appendChild(a);
      a.click();
      setTimeout(() => { a.remove(); URL.revokeObjectURL(url); }, 1500);
    });

    document.getElementById('btn-refresh').addEventListener('click', loadMeters);
    document.getElementById('btn-logout').addEventListener('click', () => {
      token = '';
      sessionStorage.removeItem(TOKEN_KEY);
      document.getElementById('key-result-card').classList.add('hidden');
      syncAuthUi();
    });

    if (token) {
      syncAuthUi();
      loadMeters();
    }
  </script>
</body>
</html>`);
});

router.get('/openapi.json', (_req, res) => {
  res.json(openApiSpec);
});

router.get('/docs', (_req, res) => {
  res.type('html').send(`<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>XP GasTech Developer API &amp; Hardware Guide</title>
  <style>
    :root { --navy:#071426; --blue:#0d47a1; --bg:#f8fafc; --ink:#0f172a; --muted:#475569; --line:#e2e8f0; }
    * { box-sizing:border-box; }
    body { margin:0; font-family:Inter,system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--ink); line-height:1.6; }
    header { background:linear-gradient(135deg,var(--navy),var(--blue)); color:#fff; padding:40px 24px; }
    .wrap { max-width:980px; margin:0 auto; }
    h1 { margin:0 0 8px; font-size:28px; letter-spacing:-0.5px; }
    header p { margin:0; color:#cbd5e1; font-size:15px; }
    main { max-width:980px; margin:28px auto 60px; padding:0 24px; display:grid; gap:22px; }
    .card { background:#fff; border:1px solid var(--line); border-radius:14px; padding:24px; }
    h2 { margin:0 0 12px; font-size:18px; color:var(--navy); }
    code, pre { font-family:ui-monospace,SFMono-Regular,Consolas,monospace; font-size:12.5px; }
    pre { background:#0b1220; color:#e2e8f0; padding:16px; border-radius:10px; overflow-x:auto; margin:10px 0 0; }
    table { width:100%; border-collapse:collapse; font-size:13.5px; }
    th, td { text-align:left; padding:10px 8px; border-bottom:1px solid var(--line); vertical-align:top; }
    th { color:var(--muted); font-size:12px; text-transform:uppercase; letter-spacing:0.6px; }
    .badge { display:inline-block; padding:2px 8px; border-radius:6px; font-size:11px; font-weight:700; background:#eff6ff; color:var(--blue); }
    .badge.hw { background:#ecfdf5; color:#065f46; }
  </style>
</head>
<body>
  <header>
    <div class="wrap">
      <h1>XP GasTech Developer &amp; Hardware API</h1>
      <p>Base URL: <code>https://api.xptechltd.com/api/v1</code> · <a href="/api/v1/openapi.json" style="color:#93c5fd;text-decoration:underline;">OpenAPI 3.0 JSON</a></p>
    </div>
  </header>
  <main>
    <section class="card">
      <h2>1. Authentication Overview</h2>
      <p><strong>Mobile App / User:</strong> <code>Authorization: Bearer &lt;jwt&gt;</code> from <code>POST /auth/login</code>.</p>
      <p><strong>Hardware (ESP32 / SIM800 / Wi-Fi Meter):</strong> <code>X-Device-Key: &lt;deviceKey&gt;</code> generated in the mobile app (<em>Settings → Hardware health &amp; IoT key</em>) or via <code>POST /meters/:id/device-key</code>.</p>
    </section>

    <section class="card">
      <h2>2. Hardware Endpoints (<code>X-Device-Key</code>)</h2>
      <table>
        <thead><tr><th>Method &amp; Path</th><th>Purpose</th></tr></thead>
        <tbody>
          <tr><td><span class="badge hw">GET</span> <code>/devices/me</code></td><td>Verify <code>X-Device-Key</code>, fetch calibration &amp; pending command count.</td></tr>
          <tr><td><span class="badge hw">POST</span> <code>/devices/handshake</code></td><td>Send <code>firmwareVersion</code>, <code>hardwareModel</code>, <code>rssi</code> on boot; returns calibration + pending <code>commands</code>.</td></tr>
          <tr><td><span class="badge hw">POST</span> <code>/devices/telemetry</code></td><td>Send single reading or <code>{ readings: [...] }</code>; auto-flags leak/low-battery + returns pending <code>commands</code>.</td></tr>
          <tr><td><span class="badge hw">POST</span> <code>/devices/events</code></td><td>Log <code>sensor_fault</code>, <code>calibrated</code>, <code>offline_sync</code>, or <code>heartbeat</code>.</td></tr>
          <tr><td><span class="badge hw">GET</span> <code>/devices/commands/pending</code></td><td>Poll &amp; claim queued commands from mobile app/admin.</td></tr>
          <tr><td><span class="badge hw">POST</span> <code>/devices/commands/:commandId/ack</code></td><td>Confirm command execution (<code>{ status: "acked" | "failed", message }</code>).</td></tr>
        </tbody>
      </table>
      <pre>curl -X POST https://api.xptechltd.com/api/v1/devices/telemetry \\
  -H "Content-Type: application/json" \\
  -H "X-Device-Key: YOUR_DEVICE_KEY" \\
  -d '{
    "gasPercentage": 82,
    "weight": 10.25,
    "batterySoc": 94,
    "temperature": 29.5,
    "batteryTemperature": 32.1,
    "emptyCylinderWeight": 14.5,
    "gasCapacity": 12.5,
    "extraWeight": 0,
    "leakLevel": 0,
    "faultAlert": false,
    "rssi": -61
  }'</pre>
      <p style="margin-top:12px;font-size:13px;color:var(--muted);">
        <strong>Supported telemetry parameters:</strong>
        <code>gasPercentage</code> (<code>percent</code>),
        <code>weight</code> (<code>weightKg</code>),
        <code>batterySoc</code> (<code>battery</code> / <code>batteryPercentage</code>),
        <code>temperature</code> (°C),
        <code>batteryTemperature</code> (°C),
        <code>emptyCylinderWeight</code> (kg),
        <code>gasCapacity</code> (kg),
        <code>extraWeight</code> (kg),
        <code>leakLevel</code> (<code>0|1|2</code>),
        and <code>faultAlert</code> (boolean or string).
      </p>
    </section>

    <section class="card">
      <h2>3. Mobile App Endpoints (<code>Bearer &lt;jwt&gt;</code>)</h2>
      <table>
        <thead><tr><th>Method &amp; Path</th><th>Purpose</th></tr></thead>
        <tbody>
          <tr><td><span class="badge">POST</span> <code>/meters</code></td><td>Register meter by <code>btAddress</code> &amp; <code>cylinderSizeKg</code>.</td></tr>
          <tr><td><span class="badge">POST</span> <code>/meters/:id/device-key</code></td><td>Generate or rotate hardware <code>X-Device-Key</code>.</td></tr>
          <tr><td><span class="badge">GET</span> <code>/devices/:id/diagnostics</code></td><td>Get computed health (<code>healthy|warning|critical</code>), readings &amp; events.</td></tr>
          <tr><td><span class="badge">PATCH</span> <code>/devices/:id/calibration</code></td><td>Update <code>tareOffsetKg</code>, <code>calibrationFactor</code>, <code>cylinderSizeKg</code>.</td></tr>
          <tr><td><span class="badge">POST</span> <code>/devices/:id/commands</code></td><td>Queue command for hardware: <code>CALIBRATE_EMPTY</code>, <code>TARE</code>, <code>SET_EMPTY</code>, <code>REBOOT</code>, <code>PING</code>, <code>SET_INTERVAL</code>.</td></tr>
          <tr><td><span class="badge">GET</span> <code>/devices/:id/commands</code></td><td>Check delivery &amp; ack status of queued commands.</td></tr>
        </tbody>
      </table>
    </section>
  </main>
</body>
</html>`);
});

module.exports = router;

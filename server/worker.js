// Pond Hockey Championships — Cloudflare Worker signaling + WebSocket relay.
// Pure MIT-licensed Workers + SQLite Durable Objects (Free Plan compatible)
// using the WebSocket Hibernation API so direct matches cost near-zero quota.

const CODE_RE = /^[0-9A-HJ-NP-TV-Z]{6}$/;
const IPV4_RE = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/;
const PROTOCOL_VERSION = "1";
const MAX_TEXT = 1024;
const MAX_BINARY = 60000;
const MAX_GUESTS = 4;
// Per-socket sliding-window rate limits (normal 60 Hz match uses <120 msgs/s).
const RATE_WINDOW_MS = 1000;
const MAX_MSGS_PER_SEC = 300;
const MAX_BYTES_PER_SEC = 1_500_000;
// Maximum lifetime for any room before automatic cleanup.
const ROOM_TTL_MS = 4 * 60 * 60 * 1000;

const SEC_HEADERS = {
  "x-content-type-options": "nosniff",
  "cache-control": "no-store",
};

function formatCode(raw) {
  return `${raw.slice(0, 3)}-${raw.slice(3, 6)}`;
}

function normalizeCode(raw) {
  return (raw || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function parseIpv4(ip) {
  if (typeof ip !== "string") return null;
  const m = ip.match(IPV4_RE);
  if (!m) return null;
  const octets = [Number(m[1]), Number(m[2]), Number(m[3]), Number(m[4])];
  if (octets.some((n) => !Number.isInteger(n) || n < 0 || n > 255)) return null;
  return octets;
}

function isPrivateIpv4(octets) {
  const [a, b] = octets;
  return (
    a === 10 ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168)
  );
}

function isDisallowedIpv4(octets) {
  const [a] = octets;
  // Reject 0.x, loopback 127.x, multicast/reserved 224-255.x.
  return a === 0 || a === 127 || a >= 224;
}

function safeEndpoint(val, { requirePrivate = false, expectedIp = "" } = {}) {
  if (typeof val !== "string" || val.length > 32) return "";
  const colon = val.lastIndexOf(":");
  if (colon <= 0) return "";
  const ip = val.slice(0, colon);
  const portStr = val.slice(colon + 1);
  if (!/^\d{1,5}$/.test(portStr)) return "";
  const port = Number(portStr);
  // Disallow well-known/privileged ports (< 1024) to prevent UDP amplification.
  if (port < 1024 || port > 65535) return "";
  const octets = parseIpv4(ip);
  if (!octets || isDisallowedIpv4(octets)) return "";
  if (requirePrivate && !isPrivateIpv4(octets)) return "";
  if (!requirePrivate && isPrivateIpv4(octets)) return "";
  if (expectedIp && parseIpv4(expectedIp) && ip !== expectedIp) return "";
  return `${ip}:${port}`;
}

function ipOf(endpoint) {
  if (typeof endpoint !== "string" || !endpoint.includes(":")) return "";
  return endpoint.slice(0, endpoint.lastIndexOf(":"));
}

export class PondRoom {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
    // Respond to keepalive pings without waking the Durable Object.
    this.ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  _hostSocket() {
    for (const ws of this.ctx.getWebSockets("host")) {
      return ws;
    }
    return null;
  }

  _guestSockets() {
    return this.ctx.getWebSockets("guest");
  }

  _sendJson(ws, obj) {
    try {
      ws.send(JSON.stringify(obj));
    } catch {
      // Peer already gone.
    }
  }

  _nextGuestId() {
    const used = new Set();
    for (const ws of this._guestSockets()) {
      const att = ws.deserializeAttachment();
      if (att && typeof att.gid === "number") used.add(att.gid);
    }
    for (let id = 2; id <= 250; id++) {
      if (!used.has(id)) return id;
    }
    return -1;
  }

  _checkRate(ws, att, byteLen) {
    const now = Date.now();
    if (!att.winStart || now - att.winStart >= RATE_WINDOW_MS) {
      att.winStart = now;
      att.winMsgs = 1;
      att.winBytes = byteLen;
    } else {
      att.winMsgs = (att.winMsgs || 0) + 1;
      att.winBytes = (att.winBytes || 0) + byteLen;
    }
    if (att.winMsgs > MAX_MSGS_PER_SEC || att.winBytes > MAX_BYTES_PER_SEC) {
      try {
        ws.close(1008, "rate_limit");
      } catch {
        // Ignore.
      }
      return false;
    }
    ws.serializeAttachment(att);
    return true;
  }

  _sendPunchPair(hostWs, guestWs) {
    const h = hostWs.deserializeAttachment() || {};
    const g = guestWs.deserializeAttachment() || {};
    if (!h.ready || !g.joined || g.relayed) return;
    const hIp = ipOf(h.pub) || h.cfIp || "";
    const gIp = ipOf(g.pub) || g.cfIp || "";
    const sameNet = Boolean(hIp && gIp && hIp === gIp);
    // Only share private LAN endpoints when both peers share the same public IP.
    this._sendJson(guestWs, {
      t: "punch",
      gid: g.gid,
      pub: h.pub || "",
      lan: sameNet ? h.lan || "" : "",
      cone: Boolean(h.cone),
      same_net: sameNet,
    });
    this._sendJson(hostWs, {
      t: "punch",
      gid: g.gid,
      pub: g.pub || "",
      lan: sameNet ? g.lan || "" : "",
      cone: Boolean(g.cone),
      same_net: sameNet,
    });
  }

  async alarm() {
    // Hard room lifetime expiry so no room can stay parked forever.
    for (const ws of this.ctx.getWebSockets()) {
      try {
        ws.close(1001, "room_expired");
      } catch {
        // Ignore.
      }
    }
  }

  async fetch(request) {
    if (request.method !== "GET" || (request.headers.get("Upgrade") || "").toLowerCase() !== "websocket") {
      return new Response("Upgrade required", { status: 426, headers: SEC_HEADERS });
    }
    const url = new URL(request.url);
    const role = url.searchParams.get("role");
    if (role !== "host" && role !== "guest") {
      return new Response("Invalid role", { status: 400, headers: SEC_HEADERS });
    }
    const code = normalizeCode(url.pathname.split("/").pop() || "");
    if (!CODE_RE.test(code)) {
      return new Response("Invalid room code", { status: 400, headers: SEC_HEADERS });
    }
    const cfIp = request.headers.get("CF-Connecting-IP") || "";

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);

    if (role === "host") {
      if (this._hostSocket() !== null) {
        this.ctx.acceptWebSocket(server, ["rejected"]);
        this._sendJson(server, { t: "err", code: "in_use", why: "Room code already in use" });
        server.close(4009, "in_use");
        return new Response(null, { status: 101, webSocket: client });
      }
      this.ctx.acceptWebSocket(server, ["host"]);
      server.serializeAttachment({
        role: "host",
        code,
        pub: "",
        lan: "",
        cone: false,
        ready: false,
        cfIp,
        winStart: Date.now(),
        winMsgs: 0,
        winBytes: 0,
      });
      await this.ctx.storage.setAlarm(Date.now() + ROOM_TTL_MS);
      this._sendJson(server, { t: "ready", code: formatCode(code) });
      return new Response(null, { status: 101, webSocket: client });
    }

    // Guest joining an existing room.
    const hostWs = this._hostSocket();
    if (hostWs === null) {
      this.ctx.acceptWebSocket(server, ["rejected"]);
      this._sendJson(server, { t: "err", code: "not_found", why: "No game found with that code" });
      server.close(4004, "not_found");
      return new Response(null, { status: 101, webSocket: client });
    }
    if (this._guestSockets().length >= MAX_GUESTS) {
      this.ctx.acceptWebSocket(server, ["rejected"]);
      this._sendJson(server, { t: "err", code: "full", why: "That game room is busy" });
      server.close(4008, "full");
      return new Response(null, { status: 101, webSocket: client });
    }
    const gid = this._nextGuestId();
    if (gid < 0) {
      server.close(4008, "full");
      return new Response(null, { status: 101, webSocket: client });
    }
    this.ctx.acceptWebSocket(server, ["guest"]);
    server.serializeAttachment({
      role: "guest",
      gid,
      pub: "",
      lan: "",
      cone: false,
      joined: false,
      relayed: false,
      cfIp,
      winStart: Date.now(),
      winMsgs: 0,
      winBytes: 0,
    });
    this._sendJson(server, { t: "hello", gid });
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws, message) {
    const att = ws.deserializeAttachment();
    if (!att || (att.role !== "host" && att.role !== "guest")) {
      return;
    }

    const byteLen = message instanceof ArrayBuffer ? message.byteLength : typeof message === "string" ? message.length : 0;
    if (!this._checkRate(ws, att, byteLen)) {
      return;
    }

    // Binary frames: raw relayed game packets.
    if (message instanceof ArrayBuffer) {
      if (message.byteLength === 0 || message.byteLength > MAX_BINARY) {
        ws.close(1009, "packet_too_large");
        return;
      }
      const bytes = new Uint8Array(message);
      if (att.role === "guest") {
        if (!att.relayed) return;
        const hostWs = this._hostSocket();
        if (!hostWs) return;
        const wrapped = new Uint8Array(bytes.byteLength + 1);
        wrapped[0] = att.gid & 0xff;
        wrapped.set(bytes, 1);
        try {
          hostWs.send(wrapped);
        } catch {
          // Host disconnected.
        }
        return;
      }
      // Host -> guest(s): first byte is target gid (0 = broadcast to all relayed guests).
      if (bytes.byteLength < 2) return;
      const target = bytes[0];
      const payload = bytes.subarray(1);
      for (const gws of this._guestSockets()) {
        const g = gws.deserializeAttachment();
        if (!g || !g.relayed) continue;
        if (target === 0 || g.gid === target) {
          try {
            gws.send(payload);
          } catch {
            // Guest disconnected.
          }
        }
      }
      return;
    }

    // Text frames: JSON signaling control messages.
    if (typeof message !== "string" || message.length > MAX_TEXT) {
      ws.close(1009, "text_too_large");
      return;
    }
    let msg;
    try {
      msg = JSON.parse(message);
    } catch {
      return;
    }
    if (!msg || typeof msg !== "object" || typeof msg.t !== "string") return;

    if (att.role === "host") {
      if (msg.t === "endpoints") {
        att.pub = safeEndpoint(msg.pub, { expectedIp: att.cfIp });
        att.lan = safeEndpoint(msg.lan, { requirePrivate: true });
        att.cone = Boolean(msg.cone);
        att.ready = true;
        ws.serializeAttachment(att);
        // Pair any guest who already joined while host was finishing STUN.
        for (const gws of this._guestSockets()) {
          this._sendPunchPair(ws, gws);
        }
      } else if (msg.t === "kick" && Number.isInteger(msg.gid) && msg.gid >= 2 && msg.gid <= 250) {
        for (const gws of this._guestSockets()) {
          const g = gws.deserializeAttachment();
          if (g && g.gid === msg.gid) {
            try {
              gws.close(1000, "kicked");
            } catch {
              // Ignore.
            }
          }
        }
      }
      return;
    }

    // Guest signaling messages.
    const hostWs = this._hostSocket();
    if (!hostWs) {
      this._sendJson(ws, { t: "host_left" });
      ws.close(1000, "host_left");
      return;
    }

    if (msg.t === "join") {
      att.pub = safeEndpoint(msg.pub, { expectedIp: att.cfIp });
      att.lan = safeEndpoint(msg.lan, { requirePrivate: true });
      att.cone = Boolean(msg.cone);
      att.joined = true;
      ws.serializeAttachment(att);
      this._sendPunchPair(hostWs, ws);
    } else if (msg.t === "direct_ok") {
      att.relayed = false;
      ws.serializeAttachment(att);
      ws.close(1000, "direct");
    } else if (msg.t === "relay") {
      if (!att.relayed) {
        att.relayed = true;
        ws.serializeAttachment(att);
        this._sendJson(hostWs, { t: "relay_join", gid: att.gid });
        this._sendJson(ws, { t: "relay_ok", gid: att.gid });
      }
    }
  }

  _handleGone(ws) {
    const att = ws.deserializeAttachment();
    if (!att) return;
    if (att.role === "host") {
      for (const gws of this._guestSockets()) {
        this._sendJson(gws, { t: "host_left" });
        try {
          gws.close(1000, "host_left");
        } catch {
          // Ignore.
        }
      }
      this.ctx.storage.deleteAlarm().catch(() => {});
    } else if (att.role === "guest" && att.relayed) {
      const hostWs = this._hostSocket();
      if (hostWs) {
        this._sendJson(hostWs, { t: "relay_left", gid: att.gid });
      }
    }
  }

  async webSocketClose(ws) {
    this._handleGone(ws);
  }

  async webSocketError(ws) {
    this._handleGone(ws);
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === "GET" && (url.pathname === "/" || url.pathname === "/health")) {
      return new Response(
        JSON.stringify({ ok: true, service: "pond-hockey-rooms", v: 1 }),
        { headers: { "content-type": "application/json", ...SEC_HEADERS } },
      );
    }
    // Filter invalid methods, non-WebSocket scanners, wrong versions and bad codes
    // at the stateless edge BEFORE invoking any Durable Object.
    if (request.method !== "GET") {
      return new Response("Method not allowed", { status: 405, headers: SEC_HEADERS });
    }
    const match = url.pathname.match(/^\/room\/([A-Za-z0-9-]+)$/);
    if (!match) {
      return new Response("Not found", { status: 404, headers: SEC_HEADERS });
    }
    if ((request.headers.get("Upgrade") || "").toLowerCase() !== "websocket") {
      return new Response("Upgrade required", { status: 426, headers: SEC_HEADERS });
    }
    if (url.searchParams.get("v") !== PROTOCOL_VERSION) {
      return new Response("Unsupported protocol version", { status: 400, headers: SEC_HEADERS });
    }
    const role = url.searchParams.get("role");
    if (role !== "host" && role !== "guest") {
      return new Response("Invalid role", { status: 400, headers: SEC_HEADERS });
    }
    const code = normalizeCode(match[1]);
    if (!CODE_RE.test(code)) {
      return new Response("Invalid room code", { status: 400, headers: SEC_HEADERS });
    }
    const id = env.ROOMS.idFromName(code);
    const stub = env.ROOMS.get(id);
    return stub.fetch(request);
  },
};

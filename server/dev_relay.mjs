// Zero-dependency local test server implementing the exact same PondRoom
// signaling + binary WebSocket relay protocol as server/worker.js.
// Used by src/dev/online_regression.gd and local offline testing.
// Usage: node server/dev_relay.mjs [port]

import http from "node:http";
import crypto from "node:crypto";

const PORT = Number(process.argv[2] || 8787);
const CODE_RE = /^[0-9A-HJ-NP-TV-Z]{6}$/;
const MAX_BINARY = 62000;
const MAX_GUESTS = 6;
const WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

const rooms = new Map(); // code -> { host: Conn|null, guests: Set<Conn> }

function formatCode(raw) {
  return `${raw.slice(0, 3)}-${raw.slice(3, 6)}`;
}

function normalizeCode(raw) {
  return (raw || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function ipOf(ep) {
  if (typeof ep !== "string" || !ep.includes(":")) return "";
  return ep.slice(0, ep.lastIndexOf(":"));
}

function safeEndpoint(val) {
  if (typeof val !== "string" || val.length > 32) return "";
  const colon = val.lastIndexOf(":");
  if (colon <= 0) return "";
  const ip = val.slice(0, colon);
  const portStr = val.slice(colon + 1);
  if (!/^\d{1,5}$/.test(portStr)) return "";
  const port = Number(portStr);
  if (port < 1024 || port > 65535) return "";
  const m = ip.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/);
  if (!m) return "";
  const oct = [Number(m[1]), Number(m[2]), Number(m[3]), Number(m[4])];
  if (oct.some((n) => n < 0 || n > 255) || oct[0] === 0 || oct[0] >= 224) return "";
  return `${ip}:${port}`;
}

function encodeFrame(opcode, payloadBuf) {
  const len = payloadBuf.length;
  let header;
  if (len < 126) {
    header = Buffer.allocUnsafe(2);
    header[0] = 0x80 | opcode;
    header[1] = len;
  } else if (len < 65536) {
    header = Buffer.allocUnsafe(4);
    header[0] = 0x80 | opcode;
    header[1] = 126;
    header.writeUInt16BE(len, 2);
  } else {
    header = Buffer.allocUnsafe(10);
    header[0] = 0x80 | opcode;
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(len), 2);
  }
  return Buffer.concat([header, payloadBuf]);
}

class WsConn {
  constructor(socket, meta) {
    this.socket = socket;
    this.meta = meta;
    this.closed = false;
    this.buf = Buffer.alloc(0);
    this.fragOp = 0;
    this.fragChunks = [];
    socket.setNoDelay(true);
    socket.on("data", (chunk) => this._onData(chunk));
    socket.on("close", () => this._emitClose());
    socket.on("error", () => this._emitClose());
  }

  sendText(text) {
    if (this.closed) return;
    try {
      this.socket.write(encodeFrame(0x1, Buffer.from(text, "utf8")));
    } catch {
      this._emitClose();
    }
  }

  sendJson(obj) {
    this.sendText(JSON.stringify(obj));
  }

  sendBinary(buf) {
    if (this.closed) return;
    try {
      this.socket.write(encodeFrame(0x2, buf));
    } catch {
      this._emitClose();
    }
  }

  close(code = 1000, reason = "") {
    if (this.closed) return;
    const rbuf = Buffer.from(reason, "utf8");
    const payload = Buffer.allocUnsafe(2 + rbuf.length);
    payload.writeUInt16BE(code, 0);
    rbuf.copy(payload, 2);
    try {
      this.socket.write(encodeFrame(0x8, payload));
    } catch {
      // Ignore.
    }
    this.socket.end();
    this._emitClose();
  }

  _emitClose() {
    if (this.closed) return;
    this.closed = true;
    if (this.onClose) this.onClose(this);
  }

  _onData(chunk) {
    this.buf = Buffer.concat([this.buf, chunk]);
    while (this.buf.length >= 2) {
      const b0 = this.buf[0];
      const b1 = this.buf[1];
      const fin = (b0 & 0x80) !== 0;
      const op = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let len = b1 & 0x7f;
      let off = 2;
      if (len === 126) {
        if (this.buf.length < 4) return;
        len = this.buf.readUInt16BE(2);
        off = 4;
      } else if (len === 127) {
        if (this.buf.length < 10) return;
        len = Number(this.buf.readBigUInt64BE(2));
        off = 10;
      }
      if (len > MAX_BINARY + 256) {
        this.close(1009, "too_large");
        return;
      }
      const need = off + (masked ? 4 : 0) + len;
      if (this.buf.length < need) return;
      let payload = Buffer.allocUnsafe(len);
      if (masked) {
        const mask = this.buf.subarray(off, off + 4);
        off += 4;
        for (let i = 0; i < len; i++) {
          payload[i] = this.buf[off + i] ^ mask[i & 3];
        }
      } else {
        this.buf.copy(payload, 0, off, off + len);
      }
      this.buf = this.buf.subarray(need);

      if (op === 0x8) {
        this.close(1000);
        return;
      }
      if (op === 0x9) {
        try { this.socket.write(encodeFrame(0xa, payload)); } catch {}
        continue;
      }
      if (op === 0xa) continue;

      let finalOp = op;
      let finalBuf = payload;
      if (!fin) {
        if (op !== 0) {
          this.fragOp = op;
          this.fragChunks = [payload];
        } else {
          this.fragChunks.push(payload);
        }
        continue;
      } else if (op === 0) {
        this.fragChunks.push(payload);
        finalOp = this.fragOp;
        finalBuf = Buffer.concat(this.fragChunks);
        this.fragOp = 0;
        this.fragChunks = [];
      }
      if (this.onMessage) this.onMessage(this, finalOp, finalBuf);
    }
  }
}

function getRoom(code) {
  let r = rooms.get(code);
  if (!r) {
    r = { host: null, guests: new Set() };
    rooms.set(code, r);
  }
  return r;
}

function nextGid(room) {
  const used = new Set([...room.guests].map((g) => g.meta.gid));
  for (let id = 2; id <= 250; id++) {
    if (!used.has(id)) return id;
  }
  return -1;
}

function sendPunchPair(room, guest) {
  const host = room.host;
  if (!host || !host.meta.ready || !guest.meta.joined || guest.meta.relayed) return;
  const hIp = ipOf(host.meta.pub);
  const gIp = ipOf(guest.meta.pub);
  const sameNet = Boolean(hIp && gIp && hIp === gIp);
  guest.sendJson({
    t: "punch",
    gid: guest.meta.gid,
    pub: host.meta.pub || "",
    lan: host.meta.lan || "",
    cone: Boolean(host.meta.cone),
    same_net: sameNet,
  });
  host.sendJson({
    t: "punch",
    gid: guest.meta.gid,
    pub: guest.meta.pub || "",
    lan: guest.meta.lan || "",
    cone: Boolean(guest.meta.cone),
    same_net: sameNet,
  });
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, `http://127.0.0.1:${PORT}`);
  if (url.pathname === "/" || url.pathname === "/health") {
    res.writeHead(200, { "content-type": "application/json" });
    res.end(JSON.stringify({ ok: true, service: "pond-hockey-rooms-dev", v: 1 }));
    return;
  }
  res.writeHead(404);
  res.end("Not found");
});

server.on("upgrade", (req, socket) => {
  const key = req.headers["sec-websocket-key"];
  if (!key) {
    socket.destroy();
    return;
  }
  const url = new URL(req.url, `http://127.0.0.1:${PORT}`);
  const match = url.pathname.match(/^\/room\/([A-Za-z0-9-]+)$/);
  if (!match) {
    socket.write("HTTP/1.1 404 Not Found\r\n\r\n");
    socket.destroy();
    return;
  }
  const code = normalizeCode(match[1]);
  if (!CODE_RE.test(code)) {
    socket.write("HTTP/1.1 400 Bad Request\r\n\r\n");
    socket.destroy();
    return;
  }
  const role = url.searchParams.get("role") === "host" ? "host" : "guest";
  const accept = crypto.createHash("sha1").update(key + WS_GUID).digest("base64");
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\n" +
      "Upgrade: websocket\r\n" +
      "Connection: Upgrade\r\n" +
      `Sec-WebSocket-Accept: ${accept}\r\n\r\n`,
  );

  const room = getRoom(code);
  if (role === "host") {
    if (room.host !== null) {
      const rej = new WsConn(socket, { role: "rejected" });
      rej.sendJson({ t: "err", code: "in_use", why: "Room code already in use" });
      rej.close(4009, "in_use");
      return;
    }
    const conn = new WsConn(socket, { role: "host", code, pub: "", lan: "", cone: false, ready: false });
    room.host = conn;
    conn.sendJson({ t: "ready", code: formatCode(code) });
    conn.onMessage = (_c, op, buf) => {
      if (op === 0x2) {
        if (buf.length < 2 || buf.length > MAX_BINARY) return;
        const target = buf[0];
        const payload = buf.subarray(1);
        for (const g of room.guests) {
          if (!g.meta.relayed) continue;
          if (target === 0 || g.meta.gid === target) g.sendBinary(payload);
        }
        return;
      }
      if (op !== 0x1) return;
      const text = buf.toString("utf8");
      if (text === "ping") { conn.sendText("pong"); return; }
      let msg;
      try { msg = JSON.parse(text); } catch { return; }
      if (msg.t === "endpoints") {
        conn.meta.pub = safeEndpoint(msg.pub);
        conn.meta.lan = safeEndpoint(msg.lan);
        conn.meta.cone = Boolean(msg.cone);
        conn.meta.ready = true;
        for (const g of room.guests) sendPunchPair(room, g);
      } else if (msg.t === "kick" && typeof msg.gid === "number") {
        for (const g of room.guests) {
          if (g.meta.gid === msg.gid) g.close(1000, "kicked");
        }
      }
    };
    conn.onClose = () => {
      if (room.host === conn) room.host = null;
      for (const g of [...room.guests]) {
        g.sendJson({ t: "host_left" });
        g.close(1000, "host_left");
      }
      room.guests.clear();
      rooms.delete(code);
    };
    return;
  }

  // Guest
  if (room.host === null) {
    const rej = new WsConn(socket, { role: "rejected" });
    rej.sendJson({ t: "err", code: "not_found", why: "No game found with that code" });
    rej.close(4004, "not_found");
    return;
  }
  if (room.guests.size >= MAX_GUESTS) {
    const rej = new WsConn(socket, { role: "rejected" });
    rej.sendJson({ t: "err", code: "full", why: "That game room is busy" });
    rej.close(4008, "full");
    return;
  }
  const gid = nextGid(room);
  const conn = new WsConn(socket, { role: "guest", gid, pub: "", lan: "", cone: false, joined: false, relayed: false });
  room.guests.add(conn);
  conn.sendJson({ t: "hello", gid });
  conn.onMessage = (_c, op, buf) => {
    if (op === 0x2) {
      if (!conn.meta.relayed || !room.host || buf.length === 0 || buf.length > MAX_BINARY) return;
      const wrapped = Buffer.allocUnsafe(buf.length + 1);
      wrapped[0] = gid & 0xff;
      buf.copy(wrapped, 1);
      room.host.sendBinary(wrapped);
      return;
    }
    if (op !== 0x1) return;
    const text = buf.toString("utf8");
    if (text === "ping") { conn.sendText("pong"); return; }
    let msg;
    try { msg = JSON.parse(text); } catch { return; }
    if (!room.host) {
      conn.sendJson({ t: "host_left" });
      conn.close(1000, "host_left");
      return;
    }
    if (msg.t === "join") {
      conn.meta.pub = safeEndpoint(msg.pub);
      conn.meta.lan = safeEndpoint(msg.lan);
      conn.meta.cone = Boolean(msg.cone);
      conn.meta.joined = true;
      sendPunchPair(room, conn);
    } else if (msg.t === "direct_ok") {
      conn.meta.relayed = false;
      conn.close(1000, "direct");
    } else if (msg.t === "relay") {
      if (!conn.meta.relayed) {
        conn.meta.relayed = true;
        room.host.sendJson({ t: "relay_join", gid });
        conn.sendJson({ t: "relay_ok", gid });
      }
    }
  };
  conn.onClose = () => {
    room.guests.delete(conn);
    if (conn.meta.relayed && room.host) {
      room.host.sendJson({ t: "relay_left", gid });
    }
  };
});

server.listen(PORT, "127.0.0.1", () => {
  console.log(`POND_RELAY_READY ws://127.0.0.1:${PORT}`);
});

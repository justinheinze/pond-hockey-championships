# Warming House Hockey Room Server (Cloudflare Worker)

Tiny signaling + WebSocket relay server for Warming House Hockey online play.

- **Direct first:** coordinates UDP hole punching between host and guests using free STUN servers (zero extra latency, zero open router ports).
- **Automatic fallback:** if a guest's router or mobile hotspot blocks direct UDP, only that guest falls back through this Worker's WebSocket relay — inside the exact same match.
- **Free Plan compatible:** uses SQLite-backed Durable Objects + the WebSocket Hibernation API (`100,000` free requests/day with `20:1` WebSocket message counting).

## Deploy your own (free Cloudflare account)

```bash
cd server
npx wrangler login
npx wrangler deploy
```

Then set `NetSession.DEFAULT_RELAY_URL` in `src/net/net_session.gd` to your deployed `wss://<name>.<subdomain>.workers.dev` URL (or pass `--relay=wss://...` on the command line to override it without rebuilding).

## Run locally for testing

```bash
node server/dev_relay.mjs 8787
```

Then launch the game with `--relay=ws://127.0.0.1:8787`.

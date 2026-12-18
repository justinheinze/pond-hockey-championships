#!/usr/bin/env python3
"""Batch-generate pre-rendered ElevenLabs .ogg broadcast announcer clips.

Reads audio/announcer/manifest.json and renders each spoken line once at build
time into audio/announcer/<id>.mp3 (44.1 kHz mono MP3, loudness-normalized
to -16 LUFS / -1.5 dBTP via ffmpeg). Shipped Mac/Windows builds bundle the .mp3
files directly — zero API keys shipped, zero runtime latency, zero ongoing cost.

Usage:
  python3 tools/generate_announcer.py --dry-run
  ELEVENLABS_API_KEY=... python3 tools/generate_announcer.py --list-voices
  ELEVENLABS_API_KEY=... python3 tools/generate_announcer.py \
      --voice-dave <VOICE_ID> --voice-gordy <VOICE_ID>
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "audio" / "announcer"
MANIFEST_PATH = OUT_DIR / "manifest.json"
API_BASE = "https://api.elevenlabs.io/v1"

# Curated premade ElevenLabs fallback voice IDs (overridable via CLI flags):
#   Dave (Play-by-Play): crisp, energetic male broadcast announcer ("Josh" / "Adam")
#   Gordy (Color Analyst): warm, friendly seasoned male voice ("Charlie" / "Bill")
DEFAULT_VOICES = {
    "dave": "pNInz6obpgDQGcFmaJgB",   # Adam (clear, broadcast-ready lead)
    "gordy": "pqHfZKP75CvOlQylNhV4",  # Bill (warm, seasoned color analyst)
}

# TTS-only phonetic overrides (keeps authentic spelling in manifest.json / HUD chyron).
PRONUNCIATIONS = {
    "Nokomis": "Nakohmiss",  # Minneapolis pronunciation: nah-COH-miss
}


def tts_text(display_text: str) -> str:
    spoken = display_text
    for word, phonetic in PRONUNCIATIONS.items():
        spoken = spoken.replace(word, phonetic)
    return spoken


def load_api_key(args: argparse.Namespace) -> str:
    if args.api_key_file:
        return Path(args.api_key_file).read_text(encoding="utf-8").strip()
    key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    return key


def api_request(path: str, api_key: str, payload: dict | None = None, accept: str = "application/json") -> bytes:
    url = f"{API_BASE}{path}"
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        method="POST" if data is not None else "GET",
        headers={
            "xi-api-key": api_key,
            "Accept": accept,
            **({"Content-Type": "application/json"} if data is not None else {}),
        },
    )
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=45) as resp:
                return resp.read()
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", errors="replace")
            if e.code in (429, 500, 502, 503, 504) and attempt < 3:
                wait = 1.5 * (2 ** attempt)
                print(f"  [retry {attempt + 1}] HTTP {e.code}, waiting {wait:.1f}s...", file=sys.stderr)
                time.sleep(wait)
                continue
            raise RuntimeError(f"ElevenLabs API HTTP {e.code}: {body[:300]}") from e
    raise RuntimeError("ElevenLabs API failed after retries")


def list_voices(api_key: str) -> None:
    raw = api_request("/voices", api_key)
    voices = json.loads(raw).get("voices", [])
    print(f"Found {len(voices)} voices in your ElevenLabs account:")
    for v in voices:
        labels = v.get("labels") or {}
        desc = ", ".join(f"{k}={val}" for k, val in labels.items() if val)
        print(f"  {v.get('voice_id')}  {v.get('name', ''):<20}  {desc}")


def master_to_mp3(mp3_bytes: bytes, dest_mp3: Path) -> None:
    with tempfile.NamedTemporaryFile(suffix=".mp3", delete=False) as tmp:
        tmp.write(mp3_bytes)
        tmp_path = Path(tmp.name)
    try:
        # Broadcast voice mastering: gentle 80 Hz rumble cut, -16 LUFS loudnorm, -1.5 dBTP ceiling,
        # 44.1 kHz mono 96 kbps MP3 (~35-55 KB per line, native Godot AudioStreamMP3).
        cmd = [
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(tmp_path),
            "-ac", "1", "-ar", "44100",
            "-af", "highpass=f=80,loudnorm=I=-16:TP=-1.5:LRA=9,aresample=44100",
            "-c:a", "libmp3lame", "-b:a", "96k",
            str(dest_mp3),
        ]
        subprocess.run(cmd, check=True)
    finally:
        tmp_path.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate ElevenLabs .ogg announcer voice lines.")
    parser.add_argument("--dry-run", action="store_true", help="Print manifest stats and exit without calling API.")
    parser.add_argument("--list-voices", action="store_true", help="List ElevenLabs voices available on your account.")
    parser.add_argument("--api-key-file", help="Path to file containing ELEVENLABS_API_KEY (never committed).")
    parser.add_argument("--model", default="eleven_multilingual_v2", help="ElevenLabs model_id (default: eleven_multilingual_v2).")
    parser.add_argument("--voice-dave", default=DEFAULT_VOICES["dave"], help="ElevenLabs voice ID for Dave (Play-by-Play).")
    parser.add_argument("--voice-gordy", default=DEFAULT_VOICES["gordy"], help="ElevenLabs voice ID for Gordy (Color Analyst).")
    parser.add_argument("--only", help="Comma-separated list of line IDs or categories to generate.")
    parser.add_argument("--force", action="store_true", help="Re-render existing .ogg files.")
    args = parser.parse_args()

    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    speakers: dict = manifest["speakers"]
    lines: list[dict] = manifest["lines"]

    if args.only:
        want = {s.strip() for s in args.only.split(",") if s.strip()}
        lines = [ln for ln in lines if ln["id"] in want or ln["category"] in want]

    dave_chars = sum(len(ln["text"]) for ln in lines if ln["speaker"] == "dave")
    gordy_chars = sum(len(ln["text"]) for ln in lines if ln["speaker"] == "gordy")
    existing = sum(1 for ln in lines if (OUT_DIR / f"{ln['id']}.mp3").exists())
    to_render = [ln for ln in lines if args.force or not (OUT_DIR / f"{ln['id']}.mp3").exists()]
    pending_chars = sum(len(ln["text"]) for ln in to_render)

    if args.dry_run:
        print(f"Manifest: {MANIFEST_PATH}")
        print(f"Total lines: {len(lines)} (Dave PBP: {dave_chars} chars, Gordy Color: {gordy_chars} chars, Total: {dave_chars + gordy_chars} chars)")
        print(f"Already rendered: {existing} / {len(lines)}")
        print(f"Pending render: {len(to_render)} lines ({pending_chars} chars)")
        print(f"Model: {args.model}")
        print(f"Voices: dave={args.voice_dave}  gordy={args.voice_gordy}")
        return 0

    api_key = load_api_key(args)
    if not api_key:
        print("ERROR: Set ELEVENLABS_API_KEY or pass --api-key-file.", file=sys.stderr)
        return 2

    if args.list_voices:
        list_voices(api_key)
        return 0

    voice_map = {"dave": args.voice_dave, "gordy": args.voice_gordy}
    print(f"Rendering {len(to_render)} voice lines ({pending_chars} chars) with model={args.model}...")
    for idx, ln in enumerate(to_render, 1):
        sp_key = ln["speaker"]
        sp = speakers[sp_key]
        voice_id = voice_map[sp_key]
        dest = OUT_DIR / f"{ln['id']}.mp3"
        payload = {
            "text": tts_text(ln.get("tts_text") or ln["text"]),
            "model_id": args.model,
            "voice_settings": {
                "stability": sp.get("stability", 0.45),
                "similarity_boost": sp.get("similarity_boost", 0.78),
                "style": sp.get("style", 0.45),
                "use_speaker_boost": True,
            },
        }
        mp3 = api_request(f"/text-to-speech/{voice_id}?output_format=mp3_44100_128", api_key, payload, accept="audio/mpeg")
        master_to_mp3(mp3, dest)
        print(f"  [{idx:>3}/{len(to_render)}] {dest.name} ({dest.stat().st_size // 1024} KB) - {sp['name']}: {ln['text'][:55]}")
        time.sleep(0.18)

    print("Done! Run `godot --headless --path . --import` to import the rendered .mp3 assets.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

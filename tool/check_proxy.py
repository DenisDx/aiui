#!/usr/bin/env python3
"""Check the aiui WebSocket voice path through the aiui_services provider proxy.

Reads an aiui config json5 (the same artifact the app loads), builds the proxy
WebSocket URL and subprotocol credentials exactly like the Web client does, then
opens a connection and reports what happens. Optionally:

  * --text "…"   send one text turn (Qwen Live is voice-only, so a text turn
                 usually produces no reply — kept for completeness);
  * --audio F.wav send a speech recording (PCM 16k/mono/16-bit after conversion),
                 then print the model's transcript.

Contract: /workspace/aiui_services/docs/aiui_proxy_contract.md §2, §4, §5.
Secret values are never printed — only their names and lengths.

Usage::

    python3 tool/check_proxy.py local_aiui.config.json5 --audio speech.wav

`websockets` is required (available in the aiui_services venv); json5 parsing and
WAV conversion are self-contained (stdlib only).
"""

from __future__ import annotations

import argparse
import array
import asyncio
import base64
import json
import sys
import wave
from pathlib import Path
from urllib.parse import quote

# --- websockets import with a venv fallback -------------------------------

try:
    from websockets.asyncio.client import connect  # noqa: F401
    from websockets.exceptions import ConnectionClosed
except ImportError:  # try the aiui_services venv site-packages
    import glob

    for sp in glob.glob("/workspace/aiui_services/.venv/lib/python*/site-packages"):
        sys.path.insert(0, sp)
    try:
        from websockets.asyncio.client import connect
        from websockets.exceptions import ConnectionClosed
    except ImportError:
        sys.stderr.write(
            "websockets is not installed. Run with the aiui_services venv:\n"
            "  /workspace/aiui_services/.venv/bin/python tool/check_proxy.py <config>\n"
        )
        sys.exit(2)


# --- minimal JSON5 parser (stdlib only) -----------------------------------

def _skip_ws(text: str, i: int) -> int:
    n = len(text)
    while i < n:
        c = text[i]
        if c in " \t\r\n":
            i += 1
        elif c == "/" and i + 1 < n and text[i + 1] == "/":
            nl = text.find("\n", i + 2)
            i = n if nl < 0 else nl + 1
        elif c == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            if end < 0:
                raise ValueError("unterminated block comment")
            i = end + 2
        else:
            break
    return i


def _parse_value(text: str, i: int):
    i = _skip_ws(text, i)
    c = text[i]
    if c == "{":
        return _parse_object(text, i)
    if c == "[":
        return _parse_array(text, i)
    if c in "\"'":
        return _parse_string(text, i)
    if text.startswith("true", i):
        return True, i + 4
    if text.startswith("false", i):
        return False, i + 5
    if text.startswith("null", i):
        return None, i + 4
    j = i
    while j < len(text) and text[j] in "-+0123456789.eE":
        j += 1
    if j == i:
        raise ValueError(f"unexpected character at {i}: {text[i]!r}")
    tok = text[i:j]
    try:
        return float(tok), j
    except ValueError:
        return int(tok), j


def _parse_string(text: str, i: int):
    quote = text[i]
    i += 1
    out = []
    while i < len(text):
        c = text[i]
        if c == "\\":
            nxt = text[i + 1]
            out.append(
                {"n": "\n", "t": "\t", "r": "\r", '"': '"', "'": "'",
                 "\\": "\\", "/": "/"}.get(nxt, nxt)
            )
            i += 2
        elif c == quote:
            return "".join(out), i + 1
        else:
            out.append(c)
            i += 1
    raise ValueError("unterminated string")


def _parse_object(text: str, i: int):
    obj = {}
    i = _skip_ws(text, i + 1)
    while True:
        i = _skip_ws(text, i)
        if i < len(text) and text[i] == "}":
            return obj, i + 1
        if text[i] in "\"'":
            key, i = _parse_string(text, i)
        else:
            j = i
            while j < len(text) and (text[j].isalnum() or text[j] in "_$"):
                j += 1
            key = text[i:j]
            i = j
        i = _skip_ws(text, i)
        if text[i] != ":":
            raise ValueError(f"expected ':' after key {key!r}")
        value, i = _parse_value(text, i + 1)
        obj[key] = value
        i = _skip_ws(text, i)
        if i < len(text) and text[i] == ",":
            i += 1
            continue
        if i < len(text) and text[i] == "}":
            return obj, i + 1
        raise ValueError(f"expected ',' or '}}' after value at {i}")


def _parse_array(text: str, i: int):
    arr = []
    i = _skip_ws(text, i + 1)
    while True:
        i = _skip_ws(text, i)
        if i < len(text) and text[i] == "]":
            return arr, i + 1
        value, i = _parse_value(text, i)
        arr.append(value)
        i = _skip_ws(text, i)
        if i < len(text) and text[i] == ",":
            i += 1
            continue
        if i < len(text) and text[i] == "]":
            return arr, i + 1
        raise ValueError(f"expected ',' or ']' at {i}")


def parse_json5(text: str):
    value, i = _parse_value(text, 0)
    i = _skip_ws(text, i)
    if i != len(text):
        raise ValueError(f"trailing data at {i}")
    return value


def _b64url(value: str) -> str:
    return base64.urlsafe_b64encode(value.encode()).decode().rstrip("=")


def _path(d, *keys, default=None):
    for k in keys:
        if not isinstance(d, dict) or k not in d:
            return default
        d = d[k]
    return d


SERVICE_MODEL = "qwen-audio-3.1-live"
FRONTEND_MODEL = "qwen-audio-4.0-realtime-preview"
TARGET_RATE = 16000


def build_connection(cfg):
    server = _path(cfg, "debug", "server_base_url")
    token = _path(cfg, "debug_secrets", "AIUI_SERVER_API_TOKEN")
    key = _path(cfg, "debug_secrets", "DASHSCOPE_API_KEY")
    workspace = _path(cfg, "providers", "qwen", "workspace_id")
    region = _path(cfg, "providers", "qwen", "region") or "ap-southeast-1"
    base = _path(cfg, "providers", "qwen", "base_url") or None

    errors = []
    if not server:
        errors.append("debug.server_base_url is missing")
    if not token:
        errors.append("debug_secrets.AIUI_SERVER_API_TOKEN is missing")
    if not key:
        errors.append("debug_secrets.DASHSCOPE_API_KEY is missing")
    if not workspace:
        errors.append("providers.qwen.workspace_id is missing")
    if errors:
        return None, errors

    upstream = base or f"{workspace}.{region}.maas.aliyuncs.com"
    aiui_base = f"wss://{upstream}"

    if server.startswith("https://"):
        ws_origin = "wss://" + server[len("https://"):]
    elif server.startswith("http://"):
        ws_origin = "ws://" + server[len("http://"):]
    else:
        ws_origin = server
    ws_origin = ws_origin.rstrip("/")

    url = (
        f"{ws_origin}/ws/v1/proxy/dashscope/api-ws/v1/live"
        f"?aiui_base={quote(aiui_base, safe='')}&model={SERVICE_MODEL}"
    )
    subprotocols = [
        "aiui.v1",
        f"aiui.auth.{_b64url(token)}",
        f"aiui.key.{_b64url(key)}",
    ]
    return {
        "url": url,
        "subprotocols": subprotocols,
        "server": server,
        "upstream": upstream,
        "token_len": len(token),
        "key_len": len(key),
    }, None


SESSION_UPDATE = {
    "type": "session.update",
    "event_id": "evt_check_1",
    "session": {
        "model": FRONTEND_MODEL,
        "modalities": ["text", "audio"],
        "turn_detection": {"type": "duplex"},
        "input_audio_format": "pcm",
        "output_audio_format": "pcm",
        "tools": [],
        "delegation": {"type": "client"},
    },
}


def _try_json(raw):
    try:
        return json.loads(raw)
    except (ValueError, TypeError):
        return None


# --- WAV -> PCM 16 kHz mono 16-bit ---------------------------------------

def load_wav_pcm16(path: str):
    """Return (list[int16] samples at 16 kHz mono, source rate, channels)."""
    with wave.open(path, "rb") as w:
        nch = w.getnchannels()
        sw = w.getsampwidth()
        rate = w.getframerate()
        raw = w.readframes(w.getnframes())

    if sw == 2:
        samples = list(array.array("h", raw))
    elif sw == 1:
        samples = [(b - 128) << 8 for b in raw]
    elif sw == 3:
        samples = []
        for i in range(0, len(raw) - 2, 3):
            v = raw[i] | (raw[i + 1] << 8) | (raw[i + 2] << 16)
            if v & 0x800000:
                v -= 0x1000000
            samples.append(v >> 8)
    elif sw == 4:
        samples = [s >> 16 for s in array.array("i", raw)]
    else:
        raise ValueError(f"unsupported sample width {sw}")

    if nch > 1:  # downmix to mono
        mono = []
        for i in range(0, len(samples) - nch + 1, nch):
            mono.append(sum(samples[i:i + nch]) // nch)
        samples = mono

    if rate != TARGET_RATE:  # linear resample
        ratio = TARGET_RATE / rate
        out_len = int(len(samples) * ratio)
        res = []
        for j in range(out_len):
            pos = j / ratio
            i0 = int(pos)
            i1 = min(i0 + 1, len(samples) - 1)
            frac = pos - i0
            res.append(int(samples[i0] + (samples[i1] - samples[i0]) * frac))
        samples = res

    return samples, rate, nch


def _to_pcm16_bytes(samples):
    return array.array("h", samples).tobytes()


async def _wait_ready(ws, printer) -> bool:
    """Read frames until `session.updated`; return False on refusal/error/close."""
    while True:
        try:
            frame = await asyncio.wait_for(ws.recv(), timeout=10)
        except asyncio.TimeoutError:
            printer("TIMEOUT       : no session.updated within 10 s")
            return False
        except ConnectionClosed as e:
            printer(f"CLOSED        : code={e.code} reason={e.reason!r}")
            return False
        data = _try_json(frame)
        if not isinstance(data, dict):
            continue
        if data.get("ok") is False and "error" in data:
            err = data["error"]
            printer(f"PROXY REFUSAL : code={err.get('code')} message={err.get('message')}")
            return False
        t = data.get("type")
        if t == "error":
            printer(f"SERVER ERROR  : {data.get('error')}")
            return False
        if t == "session.created":
            printer(f"session.created: {json.dumps(data.get('session'))[:600]}")
        if t == "session.updated":
            return True


async def _send_audio(ws, samples, printer):
    """Send PCM 16k mono in 20 ms frames via session.input_audio.append."""
    frame = 320  # 320 samples = 20 ms at 16 kHz
    printer(f"audio         : {len(samples)} samples "
            f"({len(samples) / TARGET_RATE:.2f} s) at 16 kHz")
    sent = 0
    for i in range(0, len(samples), frame):
        chunk = samples[i:i + frame]
        if len(chunk) < frame:
            chunk = chunk + [0] * (frame - len(chunk))
        payload = base64.b64encode(_to_pcm16_bytes(chunk)).decode()
        await ws.send(json.dumps({
            "type": "session.input_audio.append",
            "event_id": f"evt_aud_{i // frame}",
            "audio": payload,
        }))
        sent += frame
        await asyncio.sleep(0.02)
    printer(f"sent audio    : {sent} samples ({sent / TARGET_RATE:.2f} s)")


async def _collect_transcript(ws, printer, silence=6.0) -> str:
    """Read frames until a silence gap; log every event type, accumulate output text."""
    parts = []
    seen = {}
    try:
        while True:
            frame = await asyncio.wait_for(ws.recv(), timeout=6)
            data = _try_json(frame)
            if not isinstance(data, dict):
                printer(f"\n  [non-json] {frame[:120]!r}")
                continue
            t = data.get("type")
            seen[t] = seen.get(t, 0) + 1
            if t == "session.output_transcript.delta":
                delta = data.get("delta") or ""
                parts.append(delta)
                sys.stdout.write(delta)
                sys.stdout.flush()
            elif t == "session.input_transcript.delta":
                printer(f"\n  [user-heard] {data.get('delta')!r}")
            elif t == "session.usage.updated":
                continue  # per-5s usage; do not break silence
            elif t in ("error", "session.closed", "session.delegation.created"):
                printer(f"\n  [{t}] {json.dumps(data)[:200]}")
            elif seen[t] == 1:
                printer(f"\n  [{t}] {json.dumps(data)[:160]}")
            if seen.get("session.output_transcript.delta", 0) > 0 and len(parts) > 0:
                # break after a short tail of silence post-transcript is handled
                # by the recv timeout; track only non-usage activity below
                pass
    except asyncio.TimeoutError:
        pass  # silence → end of turn
    except ConnectionClosed as e:
        printer(f"\nCLOSED        : code={e.code} reason={e.reason!r}")
    printer(f"\nevent counts  : {seen}")
    return "".join(parts)


async def run(config_path: Path, text: str | None, audio_path: str | None) -> int:
    printer = lambda s: print(s, flush=True)
    cfg = parse_json5(config_path.read_text(encoding="utf-8-sig"))
    conn, errors = build_connection(cfg)
    if errors:
        printer("CONFIG PROBLEMS:")
        for e in errors:
            printer(f"  - {e}")
        return 2

    printer(f"config        : {config_path}")
    printer(f"server        : {conn['server']}")
    printer(f"upstream base : {conn['upstream']}")
    printer(f"ws url        : {conn['url']}")
    printer(
        "subprotocols  : aiui.v1, aiui.auth.<token len=%d>, "
        "aiui.key.<key len=%d>" % (conn["token_len"], conn["key_len"])
    )

    try:
        async with connect(
            conn["url"], subprotocols=conn["subprotocols"], open_timeout=10
        ) as ws:
            printer(f"CONNECTED     : subprotocol negotiated = {ws.subprotocol!r}")
            await ws.send(json.dumps(SESSION_UPDATE))
            if not await _wait_ready(ws, printer):
                return 1
            printer("OK            : session ready (session.updated received)")

            if audio_path is not None:
                samples, src_rate, nch = load_wav_pcm16(audio_path)
                printer(f"source audio  : {audio_path} ({src_rate} Hz, {nch} ch)")
                await _send_audio(ws, samples, printer)
                print("transcript    : ", end="", flush=True)
                transcript = await _collect_transcript(ws, printer)
                printer(f"\nMODEL TEXT    : {transcript!r}")
                return 0

            if text is not None:
                await ws.send(json.dumps({
                    "type": "session.item.create",
                    "event_id": "evt_text_1",
                    "item": {
                        "role": "user",
                        "type": "message",
                        "content": [{"type": "input_text", "text": text}],
                    },
                }))
                printer(f"sent text     : {text!r}")
                print("transcript    : ", end="", flush=True)
                transcript = await _collect_transcript(ws, printer)
                printer(f"\nMODEL TEXT    : {transcript!r}")
                return 0

            printer("OK            : connected and ready (no payload sent)")
            return 0
    except ConnectionClosed as e:
        printer(f"CLOSED        : code={e.code} reason={e.reason!r}")
        return 1
    except asyncio.TimeoutError:
        printer("TIMEOUT       : no response within 10 s")
        return 1
    except Exception as e:
        printer(f"ERROR         : {type(e).__name__}: {e}")
        return 1


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("config", help="path to the aiui config json5")
    ap.add_argument("--text", help="send one text turn and print the transcript")
    ap.add_argument("--audio", help="send a speech WAV and print the transcript")
    args = ap.parse_args(argv)
    return asyncio.run(run(Path(args.config), args.text, args.audio))


if __name__ == "__main__":
    sys.exit(main())

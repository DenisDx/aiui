#!/usr/bin/env python3
"""Probe a Qwen realtime voice model through the aiui provider proxy.

Supports BOTH dialects: Qwen-Audio-Live (`qwen-audio-4.0-realtime-preview`) and
Qwen-Omni-Realtime (`qwen3.8-omni-flash-realtime`, the primary model). Connects
with the same URL + subprotocol credentials the Web client uses, sends speech
WAVs in sequence (optionally barge-in), and logs EVERY inbound event with its
full payload (audio base64 elided). Captures user ASR transcription, reply text,
and token usage.

Usage::

    # primary (Omni-Realtime)
    python3 tool/check_proxy.py local_aiui.config.json5 \
        --audio a.wav --audio b.wav --barge-delay 2.0 \
        --model qwen3.8-omni-flash-realtime

    # Live (temporary preview)
    python3 tool/check_proxy.py local_aiui.config.json5 \
        --audio a.wav --audio b.wav --barge-delay 2.0 \
        --model qwen-audio-4.0-realtime-preview

`websockets` is required (aiui_services venv); json5 + WAV conversion stdlib-only.
"""

from __future__ import annotations

import argparse
import array
import asyncio
import base64
import json
import sys
import time
import wave
from pathlib import Path
from urllib.parse import quote

try:
    from websockets.asyncio.client import connect
    from websockets.exceptions import ConnectionClosed
except ImportError:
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

def _skip_ws(text, i):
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


def _parse_value(text, i):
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


def _parse_string(text, i):
    quote = text[i]
    i += 1
    out = []
    while i < len(text):
        c = text[i]
        if c == "\\":
            nxt = text[i + 1]
            out.append({"n": "\n", "t": "\t", "r": "\r", '"': '"', "'": "'",
                        "\\": "\\", "/": "/"}.get(nxt, nxt))
            i += 2
        elif c == quote:
            return "".join(out), i + 1
        else:
            out.append(c)
            i += 1
    raise ValueError("unterminated string")


def _parse_object(text, i):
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


def _parse_array(text, i):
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


def parse_json5(text):
    value, i = _parse_value(text, 0)
    i = _skip_ws(text, i)
    if i != len(text):
        raise ValueError(f"trailing data at {i}")
    return value


def _b64url(value):
    return base64.urlsafe_b64encode(value.encode()).decode().rstrip("=")


def _path(d, *keys, default=None):
    for k in keys:
        if not isinstance(d, dict) or k not in d:
            return default
        d = d[k]
    return d


LIVE_MODEL = "qwen-audio-4.0-realtime-preview"
LIVE_SERVICE_MODEL = "qwen-audio-3.1-live"
REALTIME_MODEL = "qwen3.8-omni-flash-realtime"
TARGET_RATE = 16000


def dialect_for(model):
    return "live" if model == LIVE_MODEL else "realtime"


def build_connection(cfg, model):
    server = _path(cfg, "debug", "server_base_url")
    token = _path(cfg, "debug_secrets", "AIUI_SERVER_API_TOKEN")
    key = _path(cfg, "debug_secrets", "DASHSCOPE_API_KEY")
    workspace = _path(cfg, "providers", "qwen", "workspace_id")
    region = _path(cfg, "providers", "qwen", "region") or "ap-southeast-1"
    base = _path(cfg, "providers", "qwen", "base_url") or None
    dialect = dialect_for(model)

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

    if dialect == "live":
        upstream = base or f"{workspace}.{region}.maas.aliyuncs.com"
        path = "api-ws/v1/live"
        url_model = LIVE_SERVICE_MODEL
    else:
        upstream = base or f"{workspace}.{region}.maas.aliyuncs.com"
        path = "api-ws/v1/realtime"
        url_model = model
    aiui_base = f"wss://{upstream}"

    if server.startswith("https://"):
        ws_origin = "wss://" + server[len("https://"):]
    elif server.startswith("http://"):
        ws_origin = "ws://" + server[len("http://"):]
    else:
        ws_origin = server
    ws_origin = ws_origin.rstrip("/")

    url = (
        f"{ws_origin}/ws/v1/proxy/dashscope/{path}"
        f"?aiui_base={quote(aiui_base, safe='')}&model={url_model}"
    )
    subprotocols = [
        "aiui.v1",
        f"aiui.auth.{_b64url(token)}",
        f"aiui.key.{_b64url(key)}",
    ]
    return {"url": url, "subprotocols": subprotocols,
            "server": server, "upstream": upstream, "dialect": dialect,
            "token_len": len(token), "key_len": len(key)}, None


def load_wav_pcm16(path):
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
    if nch > 1:
        mono = []
        for i in range(0, len(samples) - nch + 1, nch):
            mono.append(sum(samples[i:i + nch]) // nch)
        samples = mono
    if rate != TARGET_RATE:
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


def _pcm_bytes(samples):
    return array.array("h", samples).tobytes()


def _elide(obj):
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            if k in ("audio", "delta") and isinstance(v, str) and len(v) > 400:
                out[k] = f"<audio {len(v)} b64 chars>"
            else:
                out[k] = _elide(v)
        return out
    if isinstance(obj, list):
        return [_elide(x) for x in obj]
    return obj


def _try_json(raw):
    try:
        return json.loads(raw)
    except (ValueError, TypeError):
        return None


def session_update(model, dialect):
    s = {
        "modalities": ["text", "audio"],
        "input_audio_format": "pcm",
        "output_audio_format": "pcm",
        "tools": [],
    }
    if dialect == "live":
        s.update({
            "model": model,
            "turn_detection": {"type": "duplex"},
            "delegation": {"type": "client"},
        })
    else:
        s.update({
            "voice": "Tina",
            "turn_detection": {
                "type": "server_vad",
                "silence_duration_ms": 800,
                "interrupt_response": True,
                "create_response": True,
            },
            "input_audio_transcription": {"model": "qwen3-asr-flash-realtime"},
        })
    return {"type": "session.update", "event_id": "evt_probe_1", "session": s}


async def _wait_ready(ws, printer):
    while True:
        try:
            frame = await asyncio.wait_for(ws.recv(), timeout=10)
        except asyncio.TimeoutError:
            printer("TIMEOUT: no session.updated within 10 s")
            return False
        except ConnectionClosed as e:
            printer(f"CLOSED: code={e.code} reason={e.reason!r}")
            return False
        data = _try_json(frame)
        if not isinstance(data, dict):
            continue
        if data.get("ok") is False and "error" in data:
            err = data["error"]
            printer(f"PROXY REFUSAL: code={err.get('code')} message={err.get('message')}")
            return False
        t = data.get("type")
        if t == "error":
            printer(f"SERVER ERROR: {json.dumps(data)}")
            return False
        if t == "session.created":
            printer(f"[session.created] {json.dumps(_elide(data))}")
        if t == "session.updated":
            return True


async def _send_audio(ws, samples, printer, tag, dialect):
    frame = 320
    ev_type = "input_audio_buffer.append" if dialect == "realtime" else "session.input_audio.append"
    printer(f"[send] {tag}: {len(samples)} samples ({len(samples)/TARGET_RATE:.2f}s)")
    for i in range(0, len(samples), frame):
        chunk = samples[i:i + frame]
        if len(chunk) < frame:
            chunk = chunk + [0] * (frame - len(chunk))
        payload = base64.b64encode(_pcm_bytes(chunk)).decode()
        await ws.send(json.dumps({
            "type": ev_type,
            "event_id": f"evt_{tag}_{i // frame}",
            "audio": payload,
        }))
        await asyncio.sleep(0.02)
    if dialect == "realtime":
        # Append ~1.2 s of silence so server_vad detects end-of-speech, then
        # commit explicitly (also covers manual mode).
        silence_frames = int(1.2 * TARGET_RATE / frame)
        for i in range(silence_frames):
            await ws.send(json.dumps({
                "type": "input_audio_buffer.append",
                "event_id": f"evt_{tag}_sil_{i}",
                "audio": base64.b64encode(_pcm_bytes([0] * frame)).decode(),
            }))
            await asyncio.sleep(0.02)
        await ws.send(json.dumps({
            "type": "input_audio_buffer.commit",
            "event_id": f"evt_commit_{tag}",
        }))
        printer(f"[commit] {tag}")


async def _collect(ws, printer, silence, max_seconds):
    output = []
    user = []
    usage_seen = None
    seen = {}
    last_activity = time.monotonic()
    started = time.monotonic()
    got_output = False
    try:
        while True:
            remaining = max_seconds - (time.monotonic() - started)
            if remaining <= 0:
                printer("[stop] max duration reached")
                break
            try:
                frame = await asyncio.wait_for(ws.recv(), timeout=min(silence, remaining))
            except asyncio.TimeoutError:
                if got_output:
                    printer("[stop] silence gap")
                    break
                continue
            data = _try_json(frame)
            if not isinstance(data, dict):
                printer(f"[raw] {frame[:200]!r}")
                continue
            t = data.get("type")
            seen[t] = seen.get(t, 0) + 1
            if t == "session.usage.updated":
                continue
            if t == "response.audio_transcript.delta":
                output.append(data.get("delta") or "")
                got_output = True
                last_activity = time.monotonic()
            elif t == "response.audio_transcript.done":
                output = [data.get("transcript") or ""]
                last_activity = time.monotonic()
            elif t == "session.output_transcript.delta":
                output.append(data.get("delta") or "")
                got_output = True
                last_activity = time.monotonic()
            elif t == "conversation.item.input_audio_transcription.delta":
                user.append((data.get("text") or "") + (data.get("stash") or ""))
                last_activity = time.monotonic()
            elif t == "conversation.item.input_audio_transcription.completed":
                user.append(data.get("transcript") or "")
                last_activity = time.monotonic()
            elif t == "response.done":
                usage_seen = _path(data, "response", "usage")
                last_activity = time.monotonic()
            elif t == "error":
                last_activity = time.monotonic()
            if t not in ("response.audio.delta",):
                pass
            printer(f"[{t}] {json.dumps(_elide(data), ensure_ascii=False)}")
            if got_output and time.monotonic() - last_activity > silence:
                printer("[stop] silence gap")
                break
    except ConnectionClosed as e:
        printer(f"[closed] code={e.code} reason={e.reason!r}")
    printer(f"[event counts] {json.dumps(seen, sort_keys=True)}")
    printer(f"[OUTPUT transcript] {json.dumps(''.join(output), ensure_ascii=False)}")
    printer(f"[USER transcript] {json.dumps(user, ensure_ascii=False)}")
    printer(f"[USAGE] {json.dumps(usage_seen, ensure_ascii=False) if usage_seen else 'none'}")
    return output, user, usage_seen, seen


async def run(cfg_path, audio_paths, model, barge_delay, silence, max_seconds):
    printer = lambda s: print(s, flush=True)
    cfg = parse_json5(Path(cfg_path).read_text(encoding="utf-8-sig"))
    conn, errors = build_connection(cfg, model)
    if errors:
        printer("CONFIG PROBLEMS:")
        for e in errors:
            printer(f"  - {e}")
        return 2
    printer(f"model         : {model} (dialect={conn['dialect']})")
    printer(f"server        : {conn['server']}")
    printer(f"ws url        : {conn['url']}")
    printer(f"audio         : {[str(p) for p in audio_paths]}")
    printer(f"barge-delay   : {barge_delay}s")

    try:
        async with connect(conn["url"], subprotocols=conn["subprotocols"],
                           open_timeout=10) as ws:
            printer(f"CONNECTED     : subprotocol = {ws.subprotocol!r}")
            await ws.send(json.dumps(session_update(model, conn["dialect"])))
            if not await _wait_ready(ws, printer):
                return 1
            printer("READY         : session.updated received")
            samples_list = []
            for p in audio_paths:
                samples, rate, nch = load_wav_pcm16(str(p))
                samples_list.append(samples)
                printer(f"[audio] {p}: {rate} Hz, {nch} ch -> {len(samples)} samples @16k")
            await _send_audio(ws, samples_list[0], printer, "a0", conn["dialect"])
            for idx, samples in enumerate(samples_list[1:], start=1):
                await asyncio.sleep(barge_delay)
                await _send_audio(ws, samples, printer, f"a{idx}", conn["dialect"])
            await _collect(ws, printer, silence, max_seconds)
            return 0
    except ConnectionClosed as e:
        printer(f"CLOSED: code={e.code} reason={e.reason!r}")
        return 1
    except asyncio.TimeoutError:
        printer("TIMEOUT: no response")
        return 1
    except Exception as e:
        printer(f"ERROR: {type(e).__name__}: {e}")
        return 1


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("config", help="path to the aiui config json5")
    ap.add_argument("--audio", action="append", required=True,
                    help="speech WAV to send (repeatable)")
    ap.add_argument("--model", default=REALTIME_MODEL,
                    help=f"frontend model (default {REALTIME_MODEL}; Live alt {LIVE_MODEL})")
    ap.add_argument("--barge-delay", type=float, default=2.0)
    ap.add_argument("--silence", type=float, default=4.0)
    ap.add_argument("--max-seconds", type=float, default=60.0)
    args = ap.parse_args(argv)
    return asyncio.run(run(args.config, args.audio, args.model,
                           args.barge_delay, args.silence, args.max_seconds))


if __name__ == "__main__":
    sys.exit(main())

"""Claude TTS server: keeps Kokoro loaded, speaks text on request.

POST /say   body = text   -> stop anything playing, speak this
POST /say?prio=1          -> same, and normal /say can't interrupt it (Jarvis)
POST /stop                -> stop speaking (anything)
GET  /status              -> {"speaking": bool, "prio": bool}

Listens on 127.0.0.1 only (CLAUDE_TTS_PORT, default 7723) so a remote machine
can reach it later through an SSH tunnel (ssh -R 7723:localhost:7723).
"""

import json
import os
import queue
import re
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import numpy as np
import soundfile as sf
from kokoro_onnx import Kokoro

DATA = os.path.expanduser(os.environ.get("CLAUDE_TTS_DATA", "~/.local/share/claude-tts"))
VOICE = os.environ.get("CLAUDE_TTS_VOICE", "bm_george")
# Seconds of silence before speech. An idle (suspended) output, Bluetooth especially, takes a
# moment to wake and drops the start of the stream; an already-running one doesn't.
LEAD_IN_ASLEEP = float(os.environ.get("CLAUDE_TTS_LEAD_IN", "0.5"))
LEAD_IN_AWAKE = 0.0


def output_asleep() -> bool:
    try:
        sink = subprocess.run(["pactl", "get-default-sink"], capture_output=True, text=True, timeout=1).stdout.strip()
        rows = subprocess.run(["pactl", "list", "sinks", "short"], capture_output=True, text=True, timeout=1).stdout
        return any(r.split("\t")[1:2] == [sink] and "SUSPENDED" in r for r in rows.splitlines())
    except Exception:
        return True
VOLUME = os.environ.get("CLAUDE_TTS_VOLUME", "1.0")  # pw-play stream volume; >1 boosts
DUCK = os.environ.get("CLAUDE_TTS_DUCK", "50%")  # other audio: RELATIVE to its current volume while speaking (50% = half as loud, never louder); "" = off

status_active = False  # a status line is being spoken: later replies wait for it instead of cutting it off
ducked: dict[int, str] = {}  # sink-input index -> volume to restore


def duck():
    """Turn other playing streams down while speaking (like a car's nav voice)."""
    if not DUCK or ducked:
        return
    try:
        inputs = json.loads(subprocess.run(["pactl", "-f", "json", "list", "sink-inputs"], capture_output=True, text=True, timeout=2).stdout or "[]")
    except Exception:
        return
    for i in inputs:
        if i.get("properties", {}).get("application.name") == "pw-play":
            continue
        vols = [v.get("value_percent", "100%") for v in i.get("volume", {}).values()]
        cur = vols[0] if vols else "100%"
        ducked[i["index"]] = cur
        try:  # relative: scale the stream's own volume, so a quiet stream is never turned UP
            target = f"{max(1, round(float(cur.rstrip('%')) * float(DUCK.rstrip('%')) / 100))}%"
        except ValueError:
            continue
        subprocess.run(["pactl", "set-sink-input-volume", str(i["index"]), target], capture_output=True)


def unduck():
    for idx, vol in list(ducked.items()):
        subprocess.run(["pactl", "set-sink-input-volume", str(idx), vol], capture_output=True)
    ducked.clear()
SPEED = float(os.environ.get("CLAUDE_TTS_SPEED", "1.05"))
PORT = int(os.environ.get("CLAUDE_TTS_PORT", "7723"))
LANG = "en-gb" if VOICE.startswith("b") else "en-us"

DEVICE = os.environ.get("CLAUDE_TTS_DEVICE", "auto")  # auto | cuda | cpu


def load_kokoro():
    """NVIDIA GPU when available (~0.2s to first audio vs ~0.6s on CPU), else CPU."""
    model, voices = f"{DATA}/kokoro-v1.0.onnx", f"{DATA}/voices-v1.0.bin"
    if DEVICE != "cpu":
        try:
            import onnxruntime as rt
            if "CUDAExecutionProvider" in rt.get_available_providers():
                rt.preload_dlls()  # CUDA/cuDNN from the nvidia-* pip packages
                opts = rt.SessionOptions()
                opts.log_severity_level = 3  # hide harmless Memcpy/ScatterND warnings
                sess = rt.InferenceSession(model, opts, providers=["CUDAExecutionProvider", "CPUExecutionProvider"])
                if "CUDAExecutionProvider" in sess.get_providers():
                    k = Kokoro.from_session(sess, voices)
                    k.create("Warm up.", voice=VOICE, lang=LANG)  # first CUDA run is slow; do it now
                    print("claude-tts: device=cuda", flush=True)
                    return k
        except Exception as e:
            print(f"claude-tts: cuda failed ({e}), using cpu", flush=True)
    print("claude-tts: device=cpu", flush=True)
    return Kokoro(model, voices)


kokoro = load_kokoro()
lock = threading.Lock()
generation = 0  # bump to cancel the current job
player: subprocess.Popen | None = None
speaking = False
prio_active = False


def chunks(text: str, limit: int = 220):
    """Split into sentence groups. First chunk = first sentence alone, so audio starts fast."""
    buf, first = "", True
    for s in re.split(r"(?<=[.!?:;])\s+|\n+", text):
        s = s.strip()
        if not s:
            continue
        if first:
            first = False
            yield s
            continue
        if buf and len(buf) + len(s) > limit:
            yield buf
            buf = s
        else:
            buf = f"{buf} {s}".strip()
    if buf:
        yield buf


def stop():
    global generation, player, status_active
    with lock:
        generation += 1
        status_active = False
        if player and player.poll() is None:
            player.kill()
        unduck()


def speak(text: str, gen: int, prio: bool, status: bool = False):
    """Synthesize chunk N+1 while chunk N plays."""
    global player, speaking, prio_active, status_active
    speaking, prio_active, status_active = True, prio, status
    q: queue.Queue = queue.Queue(maxsize=2)

    lead_first = LEAD_IN_ASLEEP if output_asleep() else LEAD_IN_AWAKE

    def synth():
        try:
            for i, c in enumerate(chunks(text)):
                if gen != generation:
                    break
                samples, sr = kokoro.create(c, voice=VOICE, speed=SPEED, lang=LANG)
                peak = float(abs(samples).max()) if len(samples) else 0
                if peak > 0:  # Kokoro output is quiet: normalize so speech sits level with music
                    samples = samples * (0.97 / peak)
                # Lead in with silence so a waking output doesn't clip the first word (see LEAD_IN_ASLEEP).
                lead = lead_first if i == 0 else LEAD_IN_AWAKE
                samples = np.concatenate([np.zeros(int(sr * lead), dtype=samples.dtype), samples])
                f = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
                sf.write(f.name, samples, sr)
                q.put(f.name)
        except Exception as e:
            print(f"synth error: {e}", flush=True)
        finally:
            q.put(None)

    threading.Thread(target=synth, daemon=True).start()
    first = True
    while (path := q.get()) is not None:
        if first and gen == generation:
            first = False
            with lock:
                duck()
        try:
            with lock:
                if gen != generation:
                    continue
                player = subprocess.Popen(["pw-play", "--volume", VOLUME, path])
            player.wait()
        finally:
            os.unlink(path)
    with lock:
        if gen == generation:
            speaking = prio_active = status_active = False
            unduck()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/status":
            self._ok(json.dumps({"speaking": speaking, "prio": prio_active}).encode())
        else:
            self._ok(b"ok")

    def do_POST(self):
        global speaking, prio_active
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        path, _, query = self.path.partition("?")
        prio = "prio=1" in query
        status = "status=1" in query
        if path == "/say" and status:  # "what I'm doing" line: never interrupts, never interrupted
            if speaking:
                return self._ok(b"busy")
            if body.strip():
                threading.Thread(target=speak, args=(body, generation, False, True), daemon=True).start()
            return self._ok(b"ok")
        if path == "/say":  # a reply waits for a status line to finish instead of cutting it off
            for _ in range(80):
                if not status_active:
                    break
                time.sleep(0.1)
        if path == "/say" and prio_active and not prio:
            return self._ok(b"busy")  # don't talk over Jarvis
        stop()
        speaking = prio_active = False
        if path == "/say" and body.strip():
            threading.Thread(target=speak, args=(body, generation, prio), daemon=True).start()
        self._ok(b"ok")

    def _ok(self, msg):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(msg)

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    print(f"claude-tts: voice={VOICE} port={PORT}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()

"""Claude TTS server: keeps Kokoro loaded, speaks text on request.

POST /say   body = text   -> stop anything playing, speak this
POST /stop                -> stop speaking
GET  /health

Listens on 127.0.0.1 only (CLAUDE_TTS_PORT, default 7723) so a remote machine
can reach it later through an SSH tunnel (ssh -R 7723:localhost:7723).
"""

import os
import queue
import re
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import soundfile as sf
from kokoro_onnx import Kokoro

DATA = os.path.expanduser(os.environ.get("CLAUDE_TTS_DATA", "~/.local/share/claude-tts"))
VOICE = os.environ.get("CLAUDE_TTS_VOICE", "bm_george")
SPEED = float(os.environ.get("CLAUDE_TTS_SPEED", "1.05"))
PORT = int(os.environ.get("CLAUDE_TTS_PORT", "7723"))
LANG = "en-gb" if VOICE.startswith("b") else "en-us"

kokoro = Kokoro(f"{DATA}/kokoro-v1.0.onnx", f"{DATA}/voices-v1.0.bin")
lock = threading.Lock()
generation = 0  # bump to cancel the current job
player: subprocess.Popen | None = None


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
    global generation, player
    with lock:
        generation += 1
        if player and player.poll() is None:
            player.kill()


def speak(text: str, gen: int):
    """Synthesize chunk N+1 while chunk N plays."""
    global player
    q: queue.Queue = queue.Queue(maxsize=2)

    def synth():
        try:
            for c in chunks(text):
                if gen != generation:
                    break
                samples, sr = kokoro.create(c, voice=VOICE, speed=SPEED, lang=LANG)
                f = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
                sf.write(f.name, samples, sr)
                q.put(f.name)
        except Exception as e:
            print(f"synth error: {e}", flush=True)
        finally:
            q.put(None)

    threading.Thread(target=synth, daemon=True).start()
    while (path := q.get()) is not None:
        try:
            with lock:
                if gen != generation:
                    continue
                player = subprocess.Popen(["pw-play", path])
            player.wait()
        finally:
            os.unlink(path)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self._ok(b"ok")

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        stop()
        if self.path == "/say" and body.strip():
            threading.Thread(target=speak, args=(body, generation), daemon=True).start()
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

"""Windows dictation worker. stdout is exclusively the VoiceWorker protocol."""

import ctypes as c
import json
import queue
import re
import sys
import threading
import time
import wave
from contextlib import contextmanager
from pathlib import Path

import numpy as np


HERE = Path(__file__).resolve().parent
MODELS = HERE / "models"
WINDOWS = sys.platform == "win32"
if not WINDOWS and not MODELS.exists():
    MODELS = Path.home() / ".tinyasr-app/models"
RATE = 16000
P, S, N, U = c.c_void_p, c.c_char_p, c.c_size_t, c.c_uint32


class Runtime:
    def __init__(self):
        path = HERE / "tinyasr.dll" if WINDOWS else (
            HERE.parent / ".build/win-test-runtime/release/libtinyasr.dylib"
        )
        self.lib = c.CDLL(str(path))
        signatures = {
            "tinylid_load": (P, P, N),
            "tinylid_set_vad": (c.c_int, P, P, N),
            "tinylid_set_threads": (None, P, U),
            "tinylid_detect": (c.c_int, P, P, N, S, P, N, P),
            "tinylid_free": (None, P),
            "tinyasr_load_file": (P, S, S, P, N),
            "tinyasr_set_threads": (None, P, U),
            "tinyasr_free": (None, P),
            "tinyasr_file_new": (P, P, S, U, P, N),
            "tinyasr_file_push": (None, P, P, N),
            "tinyasr_file_finish": (None, P),
            "tinyasr_file_next": (S, P),
            "tinyasr_file_free": (None, P),
            "tinyasr_session_new": (P, P, S, P, U, c.c_int, P, N),
            "tinyasr_session_push": (S, P, P, N),
            "tinyasr_session_free": (None, P),
        }
        for name, (result, *arguments) in signatures.items():
            function = getattr(self.lib, name)
            function.restype = result
            function.argtypes = arguments

    def detect(self, pcm):
        weights = (MODELS / "tinylid.bin").read_bytes()
        vad = (MODELS / "silero_vad.onnx").read_bytes()
        model = self.lib.tinylid_load(weights, len(weights))
        if not model:
            raise ValueError("Invalid language identification model.")
        try:
            if self.lib.tinylid_set_vad(model, vad, len(vad)) != 0:
                raise ValueError("Invalid voice activity model.")
            code = c.create_string_buffer(32)
            self.lib.tinylid_set_threads(model, 4)
            if self.lib.tinylid_detect(model, pcm.ctypes.data, len(pcm), b"bn,en",
                                       code, len(code), None) != 1:
                raise ValueError("No speech detected.")
            return code.value.decode()
        finally:
            self.lib.tinylid_free(model)

    @contextmanager
    def model(self, language):
        weights = MODELS / ("bn.tzf" if language == "bn" else "en-ru-uk.tzf")
        vad = MODELS / "silero_vad.onnx"
        error = c.create_string_buffer(256)
        model = self.lib.tinyasr_load_file(str(weights).encode(), str(vad).encode(), error, len(error))
        if not model:
            raise ValueError(error.value.decode(errors="replace") or "Recognition model unavailable.")
        try:
            self.lib.tinyasr_set_threads(model, 4)
            yield model
        finally:
            self.lib.tinyasr_free(model)

    def recognize(self, pcm, language):
        if not len(pcm):
            raise ValueError("Recording was empty.")
        if language == "auto":
            language = self.detect(pcm[:30 * RATE])
        # Reset full-context decoding across sustained silence, as on macOS.
        voiced = np.flatnonzero(np.abs(pcm) >= 0.005)
        if not len(voiced):
            raise ValueError("No speech detected.")
        boundaries = voiced[:-1][np.diff(voiced) > 12800] + 12801
        words = []
        with self.model(language) as model:
            for section in np.split(pcm, boundaries):
                error = c.create_string_buffer(256)
                file = self.lib.tinyasr_file_new(model, language.encode(), 4, error, len(error))
                if not file:
                    raise ValueError(error.value.decode(errors="replace"))
                try:
                    for offset in range(0, len(section), RATE * 30):
                        chunk = section[offset:offset + RATE * 30]
                        self.lib.tinyasr_file_push(file, chunk.ctypes.data, len(chunk))
                        self.drain(file, words)
                    self.lib.tinyasr_file_finish(file)
                    self.drain(file, words)
                finally:
                    self.lib.tinyasr_file_free(file)
        text = " ".join(words).strip()
        if not text:
            raise ValueError("No speech detected.")
        return text.replace("।.", "।") if language == "bn" else text

    def drain(self, file, words):
        while batch := self.lib.tinyasr_file_next(file):
            words.extend(word["text"] for word in json.loads(batch))


def read_wav(path):
    with wave.open(path, "rb") as wav:
        if (wav.getframerate(), wav.getnchannels()) != (RATE, 1):
            raise ValueError("Expected 16 kHz mono audio.")
        width = wav.getsampwidth()
        data = wav.readframes(wav.getnframes())
    if width == 1:
        return (np.frombuffer(data, dtype=np.uint8).astype(np.float32) - 128) / 128
    if width == 3:
        triples = np.frombuffer(data, dtype=np.uint8).reshape(-1, 3).astype(np.int32)
        values = (triples[:, 2] << 24) | (triples[:, 1] << 16) | (triples[:, 0] << 8)
        return values.astype(np.float32) / 2147483648
    return np.frombuffer(data, dtype=f"<i{width}").astype(np.float32) / (1 << (8 * width - 1))


def physical_microphone(sd):
    """Bind a WASAPI input endpoint with a mic form factor and hardware ancestry."""
    host = next((h for h in sd.query_hostapis() if h["name"] == "Windows WASAPI"), None)
    index = host["default_input_device"] if host else -1
    if index < 0:
        raise ValueError("No default Windows microphone.")
    device = sd.query_devices(index)
    unsafe = r"virtual|loopback|aggregate|stereo mix|what u hear|voicemeeter|cable output|soundflower|blackhole"
    portaudio = c.CDLL(sd._libname)
    if (device["max_input_channels"] < 1 or re.search(unsafe, device["name"], re.I)
            or portaudio.PaWasapi_GetDeviceRole(index) not in (4, 5)):
        raise ValueError("Select a physical microphone or headset as the default input.")
    # PortAudio owns this IMMDevice. GetId returns a separate COM allocation.
    endpoint = P()
    if portaudio.PaWasapi_GetIMMDevice(index, c.byref(endpoint)) or not endpoint:
        raise ValueError("Cannot verify the microphone endpoint.")
    vtable = c.cast(endpoint, c.POINTER(c.POINTER(P))).contents
    get_id = c.WINFUNCTYPE(c.c_long, P, c.POINTER(P))(vtable[5])
    identifier = P()
    if get_id(endpoint, c.byref(identifier)) or not identifier:
        raise ValueError("Cannot identify the microphone.")
    try:
        endpoint_id = c.wstring_at(identifier)
        if not endpoint_id.startswith("{0.0.1."):
            raise ValueError("The selected device is not a capture endpoint.")
        instance = "SWD\\MMDEVAPI\\" + endpoint_id
    finally:
        c.windll.ole32.CoTaskMemFree(identifier)
    cfg = c.windll.cfgmgr32
    node = U()
    if cfg.CM_Locate_DevNodeW(c.byref(node), instance, 0):
        raise ValueError("Cannot verify the microphone hardware.")
    for _ in range(16):
        parent = U()
        if cfg.CM_Get_Parent(c.byref(parent), node, 0):
            break
        name = c.create_unicode_buffer(512)
        if cfg.CM_Get_Device_IDW(parent, name, len(name), 0):
            break
        if name.value.upper().startswith(("HDAUDIO\\", "INTELAUDIO\\", "USB\\VID_",
                                          "BTHENUM\\", "BTHHFENUM\\", "BTHLEDEVICE\\")):
            get_state = c.WINFUNCTYPE(c.c_long, P, c.POINTER(U))(vtable[6])

            def connected():
                state = U()
                return get_state(endpoint, c.byref(state)) == 0 and state.value == 1

            return index, connected
        if name.value.upper().startswith(("ROOT\\", "SWD\\")):
            break
        node = parent
    raise ValueError("The default input could not be verified as a hardware microphone.")


class Overlay:
    def __init__(self):
        import tkinter as tk
        self.window = tk.Tk()
        window = self.window
        window.withdraw()
        window.overrideredirect(True)
        window.attributes("-topmost", True)
        window.configure(background="#16222b")
        self.label = tk.Label(window, text="Listening", fg="white", bg="#16222b",
                              font=("Segoe UI", 12), wraplength=380, padx=12, pady=8)
        self.label.pack()
        self.meter = tk.Canvas(window, width=160, height=4, bg="#35454d", highlightthickness=0)
        self.meter.pack(pady=(0, 8))
        self.bar = self.meter.create_rectangle(0, 0, 1, 4, fill="#ff5151", outline="")
        window.update_idletasks()
        window.geometry(f"+{max(0, window.winfo_screenwidth() // 2 - 100)}+{max(0, window.winfo_screenheight() - 148)}")
        hwnd = P(int(str(window.tk.call("wm", "frame", window._w)), 0))
        user = c.windll.user32
        style = user.GetWindowLongW(hwnd, -20)
        user.SetWindowLongW(hwnd, -20, style | 0x08000000 | 0x80 | 0x20)
        window.deiconify()

    def update(self, level, caption):
        self.meter.coords(self.bar, 0, 0, min(160, 160 * level * 6), 4)
        if caption:
            self.label.configure(text=caption)
        self.window.update()

    def show_finishing(self):
        self.meter.itemconfigure(self.bar, fill="#38c7ea")
        self.meter.coords(self.bar, 0, 0, 160, 4)
        if self.label.cget("text") == "Listening":
            self.label.configure(text="Finishing…")
        self.window.update()


def preview(runtime, language, audio, captions, done):
    def next_chunk():
        while not done.is_set():
            try:
                return audio.get(timeout=0.1)
            except queue.Empty:
                pass
        return None

    initial = []
    if language == "auto":
        while not done.is_set():
            chunk = next_chunk()
            if chunk is None:
                return
            initial.append(chunk)
            if sum(map(len, initial)) >= 20480:
                try:
                    language = runtime.detect(np.concatenate(initial))
                    break
                except ValueError:
                    initial = [np.concatenate(initial)[-10240:]]
    if done.is_set():
        return
    with runtime.model(language) as model:
        error = c.create_string_buffer(256)
        session = runtime.lib.tinyasr_session_new(model, language.encode(), None, 4, 0, error, len(error))
        if not session:
            return
        committed = []
        try:
            pending = np.concatenate(initial) if initial else next_chunk()
            while pending is not None and not done.is_set():
                events = runtime.lib.tinyasr_session_push(session, pending.ctypes.data, len(pending))
                for event in json.loads(events or b"[]"):
                    if event["type"] == "commit":
                        committed = (committed + event["words"])[-16:]
                        words = committed
                    elif event["type"] == "partial":
                        words = (committed + event["open"] + event["tail"])[-16:]
                    else:
                        continue
                    captions.put(" ".join(w["text"] for w in words))
                pending = next_chunk()
        finally:
            runtime.lib.tinyasr_session_free(session)


def capture(runtime, language, cloud=None):
    import sounddevice as sd
    index, connected = physical_microphone(sd)
    recording = []
    audio = queue.SimpleQueue()
    captions = queue.SimpleQueue()
    commands = queue.SimpleQueue()
    done = threading.Event()
    failed = threading.Event()
    last_block = time.monotonic()
    level = 0.0
    live = None

    def receive(data, frames, timing, status):
        nonlocal last_block, level
        if status and not getattr(status, "input_overflow", False):
            failed.set()
            raise sd.CallbackAbort
        chunk = data[:, 0].copy()
        if live is not None:
            live.push((chunk.clip(-1, 1) * 32767).astype("<i2").tobytes())
        else:
            recording.append(chunk)
            if hud is not None:
                audio.put(chunk)
        level = float(np.max(np.abs(chunk)))
        last_block = time.monotonic()

    def run_preview():
        try:
            preview(runtime, language, audio, captions, done)
        except Exception:
            pass  # Final recognition uses the complete recording independently.

    hud = None
    thread = None
    finished = False
    try:
        try:
            hud = Overlay()
        except Exception:
            pass
        if cloud:
            from soniox_windows import LiveSession
            live = LiveSession(language, *cloud, on_caption=captions.put if hud else None)
        threading.Thread(target=lambda: commands.put(sys.stdin.readline().rstrip("\r\n")),
                         daemon=True).start()
        with sd.InputStream(device=index, channels=1, samplerate=RATE, dtype="float32",
                            blocksize=1600, callback=receive,
                            extra_settings=sd.WasapiSettings(auto_convert=True)) as stream:
            last_block = time.monotonic()
            print("READY", flush=True)
            if hud and not cloud:
                thread = threading.Thread(target=run_preview, daemon=True)
                thread.start()
            last_check = 0.0
            while True:
                now = time.monotonic()
                if now - last_check >= 0.25:
                    if not connected():
                        raise ValueError("The selected microphone disconnected.")
                    last_check = now
                if live and live.error:
                    raise live.error
                if failed.is_set() or not stream.active or time.monotonic() - last_block > 3:
                    raise ValueError("Microphone recording ended unexpectedly.")
                try:
                    command = commands.get(timeout=0.05)
                except queue.Empty:
                    if hud:
                        caption = ""
                        while not captions.empty():
                            caption = captions.get()
                        hud.update(level, caption)
                    continue
                if command in ("", "quit"):
                    return None
                if command != "stop":
                    raise ValueError("Expected stop or quit.")
                break
        if failed.is_set() or not connected():
            raise ValueError("Microphone recording ended unexpectedly.")
        done.set()
        if hud:
            hud.show_finishing()
        if live:
            finished = True
            return live.finish()
        if thread:
            thread.join()
            thread = None
        if not recording:
            raise ValueError("Recording was empty.")
        return runtime.recognize(np.concatenate(recording), language)
    finally:
        done.set()
        if live and not finished:
            live.cancel()
        if hud:
            hud.window.destroy()
        if thread:
            thread.join()


def main():
    sys.stdout.reconfigure(encoding="utf-8", newline="\n")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace", newline="\n")
    args = sys.argv[1:]
    if len(args) in (2, 3) and args[0] == "--settings":
        sys.path.insert(0, str(HERE))
        from soniox_windows import settings
        settings(args[1], len(args) == 3 and args[2] == "1")
        return
    if not args or args[0] not in ("auto", "bn", "en"):
        raise ValueError("Usage: VoiceWorker bn|auto|en [recording.wav]")
    language = args[0]
    if len(args) == 2 and not args[1].startswith("--"):
        result = Runtime().recognize(read_wav(args[1]), language)
        if result:
            print(result, flush=True)
        return
    cloud = None
    index = 1
    while index < len(args):
        if args[index] == "--soniox":
            if index + 1 >= len(args):
                raise ValueError("Invalid Soniox model.")
            sys.path.insert(0, str(HERE))
            from soniox_windows import credential, MODELS
            if args[index + 1] not in MODELS[1:]:
                raise ValueError("Invalid Soniox model.")
            key = credential()
            if not key:
                raise ValueError("Add a Soniox key in Settings.")
            cloud = (args[index + 1], key)
            index += 2
        elif args[index] == "--pause-media":
            index += 1
        else:
            raise ValueError("Usage: VoiceWorker bn|auto|en [recording.wav]")
    result = capture(None if cloud else Runtime(), language, cloud)
    if result:
        print(result, flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)

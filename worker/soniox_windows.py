"""Windows settings and optional Soniox recognition."""
import asyncio
import ctypes as c
import json
import threading

MODELS = ("offline", "stt-rt-v6", "stt-rt-v5")
TARGET = "BixBD Voice/Soniox"


class Credential(c.Structure):
    _fields_ = [
        ("flags", c.c_uint32), ("type", c.c_uint32), ("target", c.c_wchar_p),
        ("comment", c.c_wchar_p), ("written", c.c_uint32 * 2),
        ("size", c.c_uint32), ("blob", c.c_void_p), ("persist", c.c_uint32),
        ("count", c.c_uint32), ("attributes", c.c_void_p),
        ("alias", c.c_wchar_p), ("user", c.c_wchar_p),
    ]


def credential(value=None):
    api = c.WinDLL("advapi32", use_last_error=True)
    if value is None:
        ptr = c.POINTER(Credential)()
        if api.CredReadW(TARGET, 1, 0, c.byref(ptr)):
            try:
                return c.string_at(ptr.contents.blob, ptr.contents.size).decode("ascii")
            finally:
                api.CredFree(ptr)
        if c.get_last_error() == 1168:  # ERROR_NOT_FOUND
            return ""
    elif not value:
        if api.CredDeleteW(TARGET, 1, 0) or c.get_last_error() == 1168:
            return
    else:
        blob = c.create_string_buffer(value.encode("ascii"))
        entry = Credential(type=1, target=TARGET, size=len(value), user="API key",
                           blob=c.addressof(blob), persist=2)  # Local machine
        if api.CredWriteW(c.byref(entry), 0):
            return
    raise ValueError("Cannot access Windows Credential Manager.")


def settings(current, pause_media=False):
    import tkinter as tk
    from tkinter import ttk, messagebox
    root = tk.Tk()
    root.title("Transcription settings")
    root.resizable(False, False)
    panel = ttk.Frame(root, padding=18)
    panel.pack()
    ttk.Label(panel, text="Dictation model").pack(anchor="w")
    model = ttk.Combobox(panel, state="readonly", width=44, values=(
        "Offline · TinyASR", "Soniox · stt-rt-v6", "Soniox · stt-rt-v5 (deprecated)"))
    model.current(MODELS.index(current) if current in MODELS else 0)
    model.pack(fill="x", pady=(4, 12))
    ttk.Label(panel, text="Soniox API key · Windows Credential Manager").pack(anchor="w")
    field = ttk.Entry(panel, show="•")
    field.pack(fill="x", pady=4)
    ttk.Label(panel, text="Leave blank to keep the saved key.").pack(anchor="w")
    remove = tk.BooleanVar()
    ttk.Checkbutton(panel, text="Delete saved key", variable=remove).pack(anchor="w", pady=6)
    ttk.Label(panel, wraplength=330, text="Offline keeps audio on this PC. Soniox streams audio "
              "live while you speak. Internet and API credits are required.").pack(pady=10)

    def save():
        selected = MODELS[model.current()]
        value = field.get().strip()
        try:
            if remove.get():
                if selected != "offline" or value:
                    raise ValueError("Choose Offline and clear the field to delete.")
                credential("")
            elif value:
                if not all(33 <= ord(ch) <= 126 for ch in value):
                    raise ValueError("Check the API key for invalid characters.")
                credential(value)
            elif selected != "offline" and not credential():
                raise ValueError("Enter a Soniox API key.")
        except ValueError as error:
            messagebox.showerror("Settings", str(error), parent=root)
            return
        print(json.dumps({"model": selected, "pause_media": bool(pause_media)}), flush=True)
        root.destroy()

    ttk.Button(panel, text="Save", command=save).pack(side="right")
    ttk.Button(panel, text="Cancel", command=root.destroy).pack(side="right", padx=6)
    root.bind("<Escape>", lambda event: root.destroy())
    root.mainloop()


def _check_error(reply):
    code = reply.get("error_code")
    if code is None:
        return
    if code in (401, 403):
        raise ValueError("Check your Soniox API key.")
    if code == 429:
        raise ValueError("Soniox limit reached. Check credits.")
    raise ValueError(f"Soniox error {code}. Check model and account.")


def _config(language, model):
    return dict(
        model=model,
        audio_format="pcm_s16le",
        sample_rate=16000,
        num_channels=1,
        language_hints=["en"] if language == "en" else ["bn", "en"],
    )


class Transcript:
    def __init__(self):
        self.committed = []
        self.draft = []

    def apply(self, reply):
        _check_error(reply)
        draft = []
        for token in reply.get("tokens", []):
            text = token.get("text", "")
            if text in ("<end>", "<fin>"):
                continue
            if token.get("is_final"):
                self.committed.append(text)
            else:
                draft.append(text)
        self.draft = draft
        return self.preview

    @property
    def preview(self):
        full = ("".join(self.committed) + "".join(self.draft)).strip()
        if not full:
            return ""
        words = full.split()
        return full if len(words) <= 16 else " ".join(words[-16:])

    @property
    def final_text(self):
        return "".join(self.committed).strip()


class LiveSession:
    """Stream 16 kHz mono pcm_s16le chunks to Soniox while recording."""
    CHUNK_SIZE = 3200  # 100 ms

    def __init__(self, language, model, key, on_caption=None):
        self._language = language
        self._model = model
        self._key = key
        self._on_caption = on_caption
        self._lock = threading.Lock()
        self._pending = []
        self._closed = False
        self._cancelled = False
        self._loop = None
        self._queue = None
        self._task = None
        self._result = ""
        self._error = None
        self._done = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)
        self._thread.start()

    @property
    def error(self):
        return self._error

    def push(self, pcm_bytes):
        if not pcm_bytes:
            return
        with self._lock:
            if self._closed:
                return
            if self._loop and self._queue:
                self._loop.call_soon_threadsafe(self._queue.put_nowait, pcm_bytes)
            else:
                self._pending.append(pcm_bytes)

    def finish(self, timeout=15):
        with self._lock:
            if not self._closed:
                self._closed = True
                if self._loop and self._queue:
                    self._loop.call_soon_threadsafe(self._queue.put_nowait, None)
                else:
                    self._pending.append(None)
        if not self._done.wait(timeout=timeout):
            self.cancel()
            raise ValueError("Soniox timed out. Check your connection.")
        self._thread.join(timeout=2)
        if self._error:
            raise self._error
        return self._result

    def cancel(self):
        with self._lock:
            self._closed = True
            self._cancelled = True
            loop, task = self._loop, self._task
        if loop and task:
            try:
                loop.call_soon_threadsafe(task.cancel)
            except RuntimeError:
                pass
        self._thread.join(timeout=2)

    def _run(self):
        try:
            self._result = asyncio.run(self._stream())
        except asyncio.CancelledError:
            pass
        except ValueError as exc:
            if not self._cancelled:
                self._error = exc
        except Exception:
            if not self._cancelled:
                self._error = ValueError("Soniox failed. Check connection and API key.")
        finally:
            self._done.set()

    async def _stream(self):
        from websockets.asyncio.client import connect
        loop = asyncio.get_running_loop()
        queue = asyncio.Queue()
        with self._lock:
            if self._cancelled:
                return ""
            self._loop = loop
            self._queue = queue
            self._task = asyncio.current_task()
            for item in self._pending:
                queue.put_nowait(item)
            self._pending.clear()
        transcript = Transcript()
        last_preview = ""
        async with connect(
            "wss://stt-rt.soniox.com/transcribe-websocket",
            additional_headers={"Authorization": "Bearer " + self._key},
            open_timeout=8,
            close_timeout=2,
        ) as socket:
            await socket.send(json.dumps(_config(self._language, self._model)))

            async def send_audio():
                buf = bytearray()
                while True:
                    chunk = await queue.get()
                    if chunk is None:
                        break
                    buf.extend(chunk)
                    while len(buf) >= self.CHUNK_SIZE:
                        await socket.send(bytes(buf[:self.CHUNK_SIZE]))
                        del buf[:self.CHUNK_SIZE]
                if buf:
                    await socket.send(bytes(buf))
                await socket.send("")

            sender = asyncio.create_task(send_audio())
            try:
                async for message in socket:
                    reply = json.loads(message)
                    preview = transcript.apply(reply)
                    if preview and preview != last_preview and self._on_caption:
                        last_preview = preview
                        self._on_caption(preview)
                    if reply.get("finished"):
                        return transcript.final_text
            finally:
                sender.cancel()
                await asyncio.gather(sender, return_exceptions=True)
        raise ValueError("Soniox failed. Check model, API key and credits.")

"""Check the Windows Soniox wire format without sending audio or reading credentials."""
import asyncio
import json
import runpy
import sys
import types
from pathlib import Path
from unittest.mock import patch

if "websockets" not in sys.modules:
    try:
        import websockets.asyncio.client  # noqa: F401
    except ModuleNotFoundError:
        ws = types.ModuleType("websockets")
        ws_async = types.ModuleType("websockets.asyncio")
        ws_client = types.ModuleType("websockets.asyncio.client")
        ws_client.connect = None
        ws.asyncio = ws_async
        ws_async.client = ws_client
        sys.modules.update({
            "websockets": ws,
            "websockets.asyncio": ws_async,
            "websockets.asyncio.client": ws_client,
        })

worker = runpy.run_path(str(Path(sys.argv[1]) / "soniox_windows.py"))

assert worker["_config"]("bn", "stt-rt-v6")["language_hints"] == ["bn", "en"]
assert worker["_config"]("auto", "stt-rt-v6")["language_hints"] == ["bn", "en"]
assert worker["_config"]("en", "stt-rt-v6")["language_hints"] == ["en"]

sent = []


class LiveSocket:
    def __init__(self):
        self.eof = None

    async def send(self, payload):
        sent.append(payload)
        if payload == "" and self.eof is not None:
            self.eof.set()

    def __aiter__(self):
        return self._replies()

    async def _replies(self):
        self.eof = asyncio.Event()
        if "" in sent:
            self.eof.set()
        yield json.dumps({"tokens": [{"text": "হ্যালো", "is_final": True},
                                     {"text": " দুনি", "is_final": False}]})
        await self.eof.wait()
        yield json.dumps({"tokens": [{"text": " দুনিয়া", "is_final": True},
                                     {"text": "<fin>", "is_final": True}], "finished": True})


previews = []
with patch("websockets.asyncio.client.connect") as connect:
    connect.return_value.__aenter__.return_value = LiveSocket()
    session = worker["LiveSession"]("bn", "stt-rt-v6", "test", on_caption=previews.append)
    session.push(b"\x01\x02" * 2000)  # 4000 bytes -> 3200 chunk + 800 flushed on finish
    result = session.finish(timeout=5)
    assert result == "হ্যালো দুনিয়া", result
    assert previews == ["হ্যালো দুনি", "হ্যালো দুনিয়া"], previews
    assert connect.call_args.kwargs["additional_headers"] == {"Authorization": "Bearer test"}
    assert connect.call_args.kwargs["open_timeout"] == 8
    assert json.loads(sent[0]) == dict(model="stt-rt-v6", language_hints=["bn", "en"],
                                       audio_format="pcm_s16le", sample_rate=16000, num_channels=1)
    assert sent[1] == (b"\x01\x02" * 1600)
    assert sent[2] == (b"\x01\x02" * 400)
    assert sent[3] == ""

transcript = worker["Transcript"]()
try:
    transcript.apply({"error_code": 401})
    raise AssertionError("Expected auth error")
except ValueError as exc:
    assert "API key" in str(exc)

print("Soniox Windows protocol passed")

# BixBD Voice — Offline Bangla voice typing and text-to-speech for Mac

Hold **right Option (⌥)** to dictate in Bangla or English. Release it to paste into the app you were using. To hear the words aloud, click **Speak**. BixBD Voice runs in the macOS menu bar and works offline after setup.

**বাংলা ভয়েস টাইপিং** করতে ডান ⌥ চেপে ধরে কথা বলুন। ছেড়ে দিলে কার্সর যেখানে ছিল সেখানে লেখা পেস্ট হবে। বাংলা বা ইংরেজি লেখা শুনতে **Text** বক্সে লিখুন বা পেস্ট করুন, তারপর **Speak** চাপুন।

[Build and install](#build-and-install) · [Dictation](#dictation) · [Text-to-speech](#text-to-speech) · [MIT license](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/voice-dark.png">
  <img src="docs/voice-light.png" width="408" alt="BixBD Voice with a Bengali transcript, Speak and Copy controls, and a Record button">
</picture>

## Build and install

You need an Apple Silicon Mac with macOS 15 or later, Xcode Command Line Tools with Apple Clang 17+, Rust with Cargo supporting edition 2024, [uv](https://docs.astral.sh/uv/) and [Blood 0.0.30](https://github.com/anomalyco/blood/tree/v0.0.30). The first build downloads the runtime, models and Python dependencies.

```sh
git clone https://github.com/KhBayazidAhmed/bixbd-voice.git
cd bixbd-voice
./build.sh
```

Quit any running copy of Voice, move the entire `Voice.app` to **Applications** and open it there. The build verifies the cached models and reuses a signed bundle when the inputs match. Remove `.build/voice.inputs` to force a rebuild after changing toolchains.

## Dictation

1. Open Voice and allow microphone access. Enable **Voice** in **System Settings → Privacy & Security → Accessibility** for automatic paste.
2. Click in a text field and hold **right Option (⌥)**. Speak when the red dot and microphone bars appear above the Dock. One line of live text appears just above the meter. The newest words stay visible as earlier ones scroll out. The draft may change as you speak.
3. Release the key and keep the text field focused. Voice hides the preview, transcribes the full recording, copies only the final text and requests Paste once. It never presses Return.

Choose a physical microphone in **System Settings → Sound → Input**. Voice keeps that device for the entire recording and stops if it disconnects. It rejects virtual and aggregate devices and uses only channel 1 on multichannel inputs. Voice leaves speaker playback and volume alone. Sound in the room can still reach the mic. If an audio interface mixes playback into channel 1, disable that mix on the interface.

Click the cyan X near Control Center to show or hide Voice. **Record** and **Stop** inside the window copy the result to the clipboard. **Copy** copies the current text. Closing the window leaves dictation running. Click **ⓘ** in the window or right-click the menu icon and choose **About BixBD Voice** for project links. The same menu has **Quit Voice**.

The icon changes in place. Hover for details. Voice respects **System Settings → Accessibility → Display → Reduce Motion**. Audio levels and words still update with this setting on.

| Icon | Meaning |
| --- | --- |
| Cyan microphone | Starting the microphone |
| Red waveform | Listening |
| Cyan hourglass | Transcribing locally |
| Green check | Paste requested |
| Overlapping pages | Copied |
| Orange lock, arrows or triangle | Check Accessibility, app focus or paste manually with ⌘V |
| Red exclamation mark | Open Voice for the error |

## Text-to-speech

Click in **Text** to type, paste with **⌘V**, or edit a transcript. Click **Speak** to read the whole box aloud and **Stop** to end playback. Starting a recording also stops playback. A successful transcription replaces the box. Copy any draft you want to keep before recording again.

Speech runs locally. Text containing Bangla script uses [Piper’s Bangladesh Bengali voice](https://huggingface.co/rhasspy/piper-voices/tree/8d2c956a41f53fda9e69322732b123196795ab29/bn/bn_BD/google/medium) with speaker 0, including mixed-language text. Other text uses the macOS English voice Samantha. The language selector controls dictation. Speak reads the text through a local pipe and leaves the clipboard alone.

## Settings

Choose **বাংলা**, **English** or **Auto**. Auto starts the preview after a short sample of speech, then checks the language again using up to 30 seconds for the final transcript. Language changes are saved immediately. To change the shortcut, quit Voice and edit `~/.tinyasr-app/config.json`.

```json
{"language":"bn","hotkey":"RightOption"}
```

The defaults are shown above. Other language values are `en` and `auto`. Other hotkeys are `Ctrl+Option+Space`, `Ctrl+Shift+Space` and `Cmd+Shift+Space`. Release Space to finish. “In app” means the global shortcut could not be registered.

## Troubleshooting

- **Cannot launch VoiceWorker** — Quit from the menu bar and reopen the moved app. Check that the whole bundle was installed.
- **Microphone unavailable** — Check System Settings → Privacy & Security → Microphone.
- **Allow Accessibility** — Enable the installed copy of Voice. After rebuilding, macOS may require fresh approval for the ad hoc signature. If the entry is stuck, quit Voice, run `tccutil reset Accessibility local.tinyasr.voice`, reopen Voice and approve the request.
- **Missing models** — Run `./scripts/models.sh` to verify and repair `~/.tinyasr-app/models/`.
- **Speech unavailable** — Run `./scripts/speech.sh` to set up Python 3.13 and the isolated Piper environment in `~/.tinyasr-app/speech/`. The Bangla voice, configuration and [model card](https://huggingface.co/rhasspy/piper-voices/blob/8d2c956a41f53fda9e69322732b123196795ab29/bn/bn_BD/google/medium/MODEL_CARD) are cached in `~/.tinyasr-app/models/`. English playback uses the system `say` command.

## Local data

Voice keeps the current text and its undo steps in memory. Each successful recording replaces that text. The system clipboard can retain a copy after Voice closes. The app writes temporary WAV files for recognition and deletes them after completion, cancellation or a handled error. Models, playback dependencies and settings live in `~/.tinyasr-app/`. There is no transcript database.

## Project layout

| Directory | Responsibility |
| --- | --- |
| `app/` | Blood window, state, settings, worker lifecycle and clipboard |
| `native/` | macOS menu bar, modifier keys and paste integration |
| `worker/` | Swift dictation worker and Python Bangla speech helper |
| `scripts/` | Model downloads, worker build, icons and checks |
| `tests/` | Blood tests, native menu checks and public Bangla samples |

The worker passes 16 kHz mono audio to the [pinned TinyASR runtime](https://github.com/dkaraush/tinyasr/tree/388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454). The [model files](https://huggingface.co/TelegramMessenger/TinyASR/tree/d65e22a246e70f607b2f0c8d80a8c15d7b58580a/models) include INT4 Zipformer packs, TinyLID and the Silero voice detector.

## Verify

```sh
./scripts/check.sh
```

Run in a logged-in Mac session. The checks build the app, run the Blood suite, briefly display a test menu icon and recording overlay, check microphone selection and channel isolation, transcribe two public recordings and test live updates from a growing WAV. They also synthesize both languages and transcribe the generated audio. Tests leave the microphone, clipboard and speakers alone.

To test an installed copy or time a single WAV file, run either command.

```sh
./tests/recognition.sh /Applications/Voice.app
./scripts/poc.sh tests/samples/bn_bd_camera.wav auto
```

## License and credits

BIXBD licenses the original app source under the [MIT License](LICENSE). Third-party components, models and recordings retain their own terms.

- [Blood](https://github.com/anomalyco/blood/tree/v0.0.30) and its UI toolkit use the MIT License.
- The [TinyASR runtime](https://github.com/dkaraush/tinyasr/blob/388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454/LICENSE) and [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) use Apache 2.0.
- The separate Bangla playback helper uses [Piper](https://pypi.org/project/piper-tts/1.9.3/) (GPL-3.0-or-later). See the [Bengali model card](https://huggingface.co/rhasspy/piper-voices/blob/8d2c956a41f53fda9e69322732b123196795ab29/bn/bn_BD/google/medium/MODEL_CARD) for voice data credits and terms.

The recordings are from [Google Simple Voice Questions 2.0.0](https://huggingface.co/datasets/google/mseb_svq), Heigold et al., via [MeetKai Bengali ASR Eval](https://huggingface.co/datasets/meetkai/bengali-asr-eval), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They were converted to mono PCM WAV. [Sample metadata](tests/samples/references.json) includes references and provenance.

## Contact

[BIXBD](https://www.bixbd.com/) · [info.bixbd@gmail.com](mailto:info.bixbd@gmail.com) · [GitHub issues](https://github.com/KhBayazidAhmed/bixbd-voice/issues)

For bug reports, include your macOS version and steps to reproduce. Please omit private recordings and transcripts.

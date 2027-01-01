# BixBD Voice

Offline Bangla and English dictation for Apple Silicon Macs running macOS 15 or later. Voice runs in the menu bar and keeps only the latest transcript in memory.

![BixBD Voice showing a Bangla transcript](docs/voice-light.png)

[Dark appearance](docs/voice-dark.png)

## Use Voice

1. Open Voice and allow microphone access. Enable **Voice** in **System Settings → Privacy & Security → Accessibility** for automatic paste.
2. Click in a text field and hold **right Option (⌥)**. Speak when the red dot and microphone bars appear above the Dock. One line of live text appears just above the meter. The newest words stay visible as earlier ones scroll out. The draft may change as you speak.
3. Release the key and keep the text field focused. Voice hides the preview, transcribes the full recording, copies only the final text and requests Paste once. It never presses Return.

Choose a physical microphone in **System Settings → Sound → Input**. Voice keeps that device for the entire recording and stops if it disconnects. It rejects virtual and aggregate devices and uses only channel 1 on multichannel inputs. Voice leaves speaker playback and volume alone. Sound in the room can still reach the mic. If an audio interface mixes playback into channel 1, disable that mix on the interface.

Click the cyan X near Control Center to show or hide Voice. **Record** and **Stop** inside the window copy the result to the clipboard. **Copy** copies the entire transcript again. Closing the window leaves dictation running. Right-click the menu icon to quit.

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

### Settings

Choose **বাংলা**, **English** or **Auto**. Auto starts the preview after a short sample of speech, then checks the language again using up to 30 seconds for the final transcript. Language changes are saved immediately. To change the shortcut, quit Voice and edit `~/.tinyasr-app/config.json`.

```json
{"language":"bn","hotkey":"RightOption"}
```

The defaults are shown above. Other language values are `en` and `auto`. Other hotkeys are `Ctrl+Option+Space`, `Ctrl+Shift+Space` and `Cmd+Shift+Space`. Release Space to finish. “In app” means the global shortcut could not be registered.

## Build and install

Install Xcode Command Line Tools with Apple Clang 17+, Rust with Cargo supporting edition 2024, and [Blood 0.0.30](https://github.com/anomalyco/blood/tree/v0.0.30). The first build requires internet access.

```sh
./build.sh
```

Quit any running copy before moving the entire `Voice.app` to Applications. Open it from there. The build verifies the cached models and reuses a signed bundle when the inputs match. Remove `.build/voice.inputs` to force a rebuild after changing toolchains.

- **Cannot launch VoiceWorker** — Quit from the menu bar and reopen the moved app. Check that the whole bundle was installed.
- **Microphone unavailable** — Check System Settings → Privacy & Security → Microphone.
- **Allow Accessibility** — Enable the installed copy of Voice. After rebuilding, macOS may require fresh approval for the ad hoc signature. If the entry is stuck, quit Voice, run `tccutil reset Accessibility local.tinyasr.voice`, reopen Voice and approve the request.
- **Missing models** — Run `./scripts/models.sh` to verify and repair `~/.tinyasr-app/models/`.

## Project layout

| Directory | Responsibility |
| --- | --- |
| `app/` | Blood window, state, settings, worker lifecycle and clipboard |
| `native/` | macOS menu bar, modifier keys and paste integration |
| `worker/` | Swift microphone capture, recording indicator and offline recognition |
| `scripts/` | Model downloads, worker build, icons and checks |
| `tests/` | Blood tests, native menu checks and public Bangla samples |

The worker records temporary 16 kHz mono PCM WAV, passes float samples to the [pinned TinyASR runtime](https://github.com/dkaraush/tinyasr/tree/388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454), and deletes audio on completion, cancellation or handled errors. The [model files](https://huggingface.co/TelegramMessenger/TinyASR/tree/d65e22a246e70f607b2f0c8d80a8c15d7b58580a/models) include INT4 Zipformer packs, TinyLID and the Silero voice detector. Downloads happen during setup. The system clipboard persists independently.

## Verify

```sh
./scripts/check.sh
```

Run in a logged-in Mac session. The checks build the app, run the Blood suite, briefly display a test menu icon and recording overlay, check microphone selection and channel isolation, transcribe two public recordings and test live updates from a growing WAV. They leave the microphone and clipboard alone.

To test an installed copy or time a single WAV file, run either command.

```sh
./tests/recognition.sh /Applications/Voice.app
./scripts/poc.sh tests/samples/bn_bd_camera.wav auto
```

The recordings are from [Google Simple Voice Questions 2.0.0](https://huggingface.co/datasets/google/mseb_svq), Heigold et al., via [MeetKai Bengali ASR Eval](https://huggingface.co/datasets/meetkai/bengali-asr-eval), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They were converted to mono PCM WAV. [Sample metadata](tests/samples/references.json) includes references and provenance.

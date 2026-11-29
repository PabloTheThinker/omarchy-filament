# Filament

![Filament, a listening card for Voxtype on Omarchy](assets/banner.png)

Filament is a listening card for [Voxtype](https://voxtype.io) on [Omarchy](https://omarchy.org). While a take is open, it draws a hairline of the microphone and shows the words as they are read. Enter, on the card or on the keyboard, ends the take. Voxtype then transcribes the recording and types the finished phrase into the focused field.

The words on the card stay on the card. Filament does not type them, copy them, or paste them.

## Install

Install Voxtype with Omarchy’s dictation installer if it is not already the dictation backend. The installer adds Voxtype and wtype, downloads the speech model, starts the user service, and turns on Omarchy’s dictation keys. Alt+Space toggles a take. Holding Right Alt is push-to-talk.

```bash
omarchy install dictation voxtype
```

The words on the card need Python 3. The waveform does not. Install the `python` package when `python3` is not already on the machine.

Add the plugin:

```bash
omarchy plugin add https://github.com/PabloTheThinker/omarchy-filament.git --enable
```

Omarchy clones this repository to `~/.config/omarchy/plugins/io.github.pablothethinker.filament` and places the icon on the right side of the bar. The plugin does not run an install script and does not ask for root.

To remove it, or to update a checkout later:

```bash
omarchy plugin remove io.github.pablothethinker.filament
omarchy plugin update io.github.pablothethinker.filament
```

Removal disables the plugin and deletes the checkout. Voxtype’s configuration is left unchanged.

## The card

![The line and the words while a take is open](assets/listening.png)

![Enter sends the take after a quiet pause](assets/enter.png)

## Use

The bar icon starts and stops a take. Left click toggles recording. Right click opens a small control card, where D toggles the take and Cancel drops it.

Alt+Space and Right Alt belong to Omarchy. Filament does not install those keys.

A take started from the bar icon asks Voxtype not to draw its own overlay for that take (`voxtype record toggle --no-osd`). The request does not write Voxtype’s configuration. A take started from Alt+Space or Right Alt goes through Omarchy’s dictation command, which does not pass that request, so Voxtype’s overlay can still appear when that overlay is enabled.

Once speech has been heard, two seconds of quiet shows an Enter key on the card. Speaking again hides it. Enter, on the card or on the keyboard, ends the take with `voxtype record stop`. On Hyprland, a bare Return binding is enabled only while a take is open and given back when the take ends. Other Return chords are left in place. The binding is toggled with `set_enabled` and is not removed with `unbind`, because unbinding Return would remove the other Return bindings as well.

## Requirements

| Requirement | Role |
| --- | --- |
| [Voxtype](https://voxtype.io) 1.2 or newer, with the daemon running | Recording, transcription, and typing the finished phrase |
| `voxtype-audio-bridge` | Peak, RMS, and voice-activity levels for the waveform. It ships with Voxtype. |
| PipeWire `pw-record` | The microphone capture used for the on-screen reading |
| Python 3 | Windowing that reading and writing its status file. Without Python, the waveform still runs and the words stay blank. |
| Hyprland | The physical Enter key. The on-screen Enter button does not need it. |
| `journalctl` | Following the Voxtype user service so the card can show the finished reading |

A Whisper `tiny.en` model at `$XDG_DATA_HOME/voxtype/models/ggml-tiny.en.bin` (usually `~/.local/share/voxtype/models/`) makes the on-screen reading faster. If that file is absent, the reading uses the model already configured for Voxtype. The daemon’s model is never changed.

## Limits

- Filament does not start a recording on its own. The bar icon, or a binding you already have, starts the take.
- It does not edit `~/.config/voxtype/config.toml`. Model, language, output mode, and the recording limit stay as you set them.
- It does not type a second Enter into the focused application. Stopping the take is `voxtype record stop`. Voxtype types the phrase according to its own output mode.
- It does not enable Voxtype streaming or partial typing.
- It does not ship a settings panel. Change Voxtype with `voxtype configure` or `voxtype config`.

## How it works

Voxtype writes its state to `$XDG_RUNTIME_DIR/voxtype/state`. The card follows that file and is shown only while a take is recording or transcribing.

The waveform is newline-delimited JSON from `voxtype-audio-bridge` (`peak`, `rms`, `vad`). Levels are kept in short buckets and drawn as one-pixel strokes. Quiet levels are dots. The shape is not smoothed.

The on-screen words come from `live-preview.sh`, started only while recording. It captures the default microphone, transcribes the latest four seconds, and writes `$XDG_RUNTIME_DIR/omarchy-filament/preview.json`. The first reading starts after a little under half a second of audio, then updates as new audio arrives. It is a phrase at a time, not one token at a time. The shell stops that process when the recording stops. A short list of known Whisper hallucinations, such as “thanks for watching”, is dropped when that phrase is the entire reading.

## Security

Omarchy plugins are unsandboxed. Filament runs as your user. It launches `voxtype`, `voxtype-audio-bridge`, `pw-record`, `python3`, `journalctl`, and, on Hyprland, `hyprctl`. It does not download scripts, change sudoers, or rewrite configuration files.

A marketplace listing, if one is approved, is a catalog check. It is not a security review.

## License

MIT. See [LICENSE](LICENSE).

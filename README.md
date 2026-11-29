# Filament

A listening card for [Voxtype](https://voxtype.io) on [Omarchy](https://omarchy.org).

While a take is open, the card shows a hairline waveform of the microphone and the words as they are read. Enter, on the keyboard or on the card, ends the take. Voxtype then transcribes it and types the finished phrase into the focused field.

The words on the card stay on the card. This plugin never types, copies, or pastes them.

## The card

![The line and the words while a take is open](assets/listening.png)

![Enter sends the take after a quiet pause](assets/enter.png)

## Install

Set up Voxtype with Omarchy’s installer if it is not already the dictation backend. That installs Voxtype and wtype, downloads the speech model, and starts the user service. It also turns on Omarchy’s dictation keys: Alt+Space toggles a take, and holding Right Alt is push-to-talk.

```bash
omarchy install dictation voxtype
```

The words on the card need Python 3. The waveform does not. Install the `python` package when `python3` is not already on the machine.

Then add the plugin:

```bash
omarchy plugin add https://github.com/PabloTheThinker/omarchy-filament.git --enable
```

Omarchy clones the repository into `~/.config/omarchy/plugins/io.github.pablothethinker.filament` and puts the icon on the right side of the bar. The plugin does not run an install script and does not ask for root.

Start a take from the bar icon, with Alt+Space, or by holding Right Alt. This plugin does not add those keys. A take started from the bar icon asks Voxtype not to draw its own overlay for that take. That does not change Voxtype’s configuration. A take started from Alt+Space or Right Alt goes through Omarchy’s dictation command, which does not pass that request, so Voxtype’s own overlay can appear as well when that overlay is enabled.

## Remove

```bash
omarchy plugin remove io.github.pablothethinker.filament
```

That disables the plugin and deletes the git checkout. It does not change Voxtype's configuration.

To pull a newer commit later:

```bash
omarchy plugin update io.github.pablothethinker.filament
```

## What you get

- A bar icon. Left click starts or stops a take. Right click opens a small control card. From that card, D starts or stops, and Cancel drops the take.
- A card at the bottom of the screen while Voxtype is recording or transcribing.
- A hairline waveform driven by `voxtype-audio-bridge`. Quiet moments are dots. Louder moments are thin strokes.
- Words on the card, read from a short local window of the same take. The first reading starts after a little under half a second of audio, then updates as new audio arrives. It is a phrase at a time, not one token at a time.
- An Enter keycap on the card after two seconds of quiet, once speech has been heard. It hides again if you keep talking.
- The physical Enter key, on Hyprland, for the whole recording. It is enabled only while a take is open and given back when the take ends. Other Enter chords are left alone.

## Dependencies

| Requirement | Used for |
| --- | --- |
| [Voxtype](https://voxtype.io) 1.2 or newer, daemon running | Recording, transcription, and typing the finished phrase |
| `voxtype-audio-bridge` | Peak, RMS, and voice-activity levels for the waveform. It ships with Voxtype. |
| PipeWire `pw-record` | The on-screen reading of the microphone |
| Python 3 | Windowing that reading and writing its status file. Without it, the waveform still runs and the words stay blank. |
| Hyprland | The physical Enter key. The on-screen Enter button does not need it. |
| `journalctl` | Watching the Voxtype user service so the card can show the finished reading |

Optional: a Whisper `tiny.en` model at `$XDG_DATA_HOME/voxtype/models/ggml-tiny.en.bin` (usually `~/.local/share/voxtype/models/`). The on-screen reading prefers it because it is faster. If it is missing, the reading uses the model already configured for Voxtype. The daemon's own model is never changed.

## What this plugin does not do

- It does not start a recording by itself. The bar icon and your own Voxtype binding do that.
- It does not change `~/.config/voxtype/config.toml`. Model, language, output mode, and the recording limit stay yours.
- It does not type a second Enter into the focused application. Stopping the take is `voxtype record stop`. Voxtype types the phrase according to its own output mode.
- It does not enable Voxtype streaming or partial typing.
- It does not ship a settings panel. Change Voxtype with `voxtype configure` or `voxtype config`.

## How the pieces fit

Voxtype writes its state to `$XDG_RUNTIME_DIR/voxtype/state`. The card follows that file.

The waveform follows newline-delimited JSON from `voxtype-audio-bridge` (`peak`, `rms`, `vad`). Nothing is smoothed into a fake shape. Levels are stored in short buckets and drawn as one-pixel strokes.

The on-screen words are a separate process, `live-preview.sh`, started only while recording. It captures the default microphone, transcribes the latest four seconds, and writes `$XDG_RUNTIME_DIR/omarchy-filament/preview.json`. The shell stops that process when the recording stops. A short list of known Whisper hallucinations, such as "thanks for watching", is dropped when that is the entire reading.

On Hyprland the card asks the compositor to enable a bare Return binding for `voxtype record stop`, and to disable that same binding when the take ends. The binding is created with `hyprctl eval` and toggled with `set_enabled`. It is not removed with `unbind`, because unbinding Return would also remove other Return bindings.

## Security

Omarchy plugins are unsandboxed. This one runs as your user. It launches `voxtype`, `voxtype-audio-bridge`, `pw-record`, `python3`, `journalctl`, and, on Hyprland, `hyprctl`. It does not download scripts, change sudoers, or rewrite configuration files.

Marketplace approval, if this repository is listed later, is a listing check. It is not a security review.

## License

MIT. See [LICENSE](LICENSE).

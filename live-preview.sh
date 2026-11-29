#!/bin/bash
# Read the default microphone while dictation is open and write the latest
# phrase to $XDG_RUNTIME_DIR/omarchy-filament/preview.json.
#
# Nothing here is typed, copied, or pasted. Voxtype still delivers the
# finished phrase on its own when the recording stops. The shell kills this
# process at that moment; the trap stops the capture and any reading still
# running.

set -u

runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
dir="$runtime/omarchy-filament"
raw="$dir/live.raw"
wav="$dir/live.wav"
flag="$dir/live.whole"
log="$dir/live.log"
out="$dir/preview.json"

if [ "${1:-}" = "--self-test" ]; then
  python3 - << 'PY'
HALL = {
    "you", "the", "i", "a", "it", "thanks", "thank you", "bye", "okay",
    "thank you for watching", "thanks for watching", "please subscribe",
    "subscribe", "you're welcome", "good night", "♪", "♪♪",
}

def junk(text):
    return text.strip().lower().strip(" .!?,;:\"'") in HALL

def parse(log):
    last = ""
    mark = "Transcription completed in "
    for line in log.splitlines():
        i = line.find(mark)
        if i < 0:
            continue
        rest = line[i + len(mark):]
        q = rest.find(': "')
        if q < 0:
            continue
        raw = rest[q + 3:]
        if raw.endswith('"'):
            raw = raw[:-1]
        last = raw.replace('\\"', '"').replace("\\n", " ").strip()
    return last

def merge(shown, last, whole):
    if not last or junk(last):
        return shown
    if whole or not shown:
        return " ".join(last.split())
    pw, nw = shown.split(), last.split()
    best = 0
    for k in range(min(len(pw), len(nw), 12), 0, -1):
        if [w.lower() for w in pw[-k:]] == [w.lower() for w in nw[:k]]:
            best = k
            break
    if best:
        text = " ".join(pw + nw[best:])
    elif [w.lower() for w in nw[:len(pw)]] == [w.lower() for w in pw]:
        text = " ".join(nw)
    else:
        text = (shown + " " + last).strip()
    return " ".join(text.split())

assert parse('INFO Transcription completed in 1.61s: "Testing, one, two."') == "Testing, one, two."
assert parse('INFO Transcription completed in 2.55s: ""') == ""
assert junk("Thanks for watching!")
assert not junk("thanks for watching this draft")
assert merge("", "hello there", True) == "hello there"
assert merge("hello there", "hello there friend", True) == "hello there friend"
assert merge("hello there", "there friend", False) == "hello there friend"
assert merge("hello there", "Thanks for watching", True) == "hello there"
print("ok")
PY
  exit $?
fi

mkdir -p "$dir"
printf '%s\n' "started $(date +%s)" > "$dir/status"
if ! command -v python3 >/dev/null 2>&1 || ! command -v pw-record >/dev/null 2>&1; then
  printf '%s\n' "preview tools missing $(date +%s)" >> "$dir/status"
  # Stay up so the card does not relaunch this script every second.
  # The waveform does not use this process. The shell stops it with the take.
  sleep infinity
  exit 0
fi
printf '%s\n' '{"text":"","at_ms":0}' > "$out"
: > "$raw"
printf '%s\n' 1 > "$flag"

rec_pid=""
job_pid=""

kill_tree() {
  local pid="${1:-}"
  [ -n "$pid" ] || return 0
  pkill -P "$pid" 2>/dev/null || true
  kill "$pid" 2>/dev/null || true
}

cleanup() {
  kill_tree "$job_pid"
  kill_tree "$rec_pid"
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

pw-record --rate 16000 --channels 1 --format s16 --latency 20ms \
  --media-role Communication \
  -P "node.name=omarchy-filament-preview" \
  -a "$raw" >"$dir/capture.err" 2>&1 &
rec_pid=$!

sleep 0.08
if ! kill -0 "$rec_pid" 2>/dev/null; then
  printf '%s\n' "capture failed $(date +%s)" >> "$dir/status"
  exit 0
fi

shown=""
last_bytes=0

while kill -0 "$rec_pid" 2>/dev/null; do
  if [ -n "$job_pid" ] && ! kill -0 "$job_pid" 2>/dev/null; then
    wait "$job_pid" 2>/dev/null || true
    job_pid=""
    next=$(PREVIEW_LOG="$log" PREVIEW_OUT="$out" PREVIEW_SHOWN="$shown" PREVIEW_FLAG="$flag" python3 - << 'PY'
import json, os, time
log_path = os.environ["PREVIEW_LOG"]
shown = os.environ.get("PREVIEW_SHOWN", "")
try:
    log = open(log_path, encoding="utf-8", errors="replace").read()
except OSError:
    log = ""
try:
    whole = open(os.environ["PREVIEW_FLAG"], encoding="utf-8").read().strip() != "0"
except OSError:
    whole = True
last = ""
mark = "Transcription completed in "
for line in log.splitlines():
    i = line.find(mark)
    if i < 0:
        continue
    rest = line[i + len(mark):]
    q = rest.find(': "')
    if q < 0:
        continue
    raw = rest[q + 3:]
    if raw.endswith('"'):
        raw = raw[:-1]
    last = raw.replace('\\"', '"').replace("\\n", " ").strip()
hall = {
    "you", "the", "i", "a", "it", "thanks", "thank you", "bye", "okay",
    "thank you for watching", "thanks for watching", "please subscribe",
    "subscribe", "you're welcome", "good night", "♪", "♪♪",
}
def junk(text):
    return text.strip().lower().strip(" .!?,;:\"'") in hall
text = shown
if last and not junk(last):
    if whole or not shown:
        text = last
    else:
        pw, nw = shown.split(), last.split()
        best = 0
        for k in range(min(len(pw), len(nw), 12), 0, -1):
            if [w.lower() for w in pw[-k:]] == [w.lower() for w in nw[:k]]:
                best = k
                break
        if best:
            text = " ".join(pw + nw[best:])
        elif [w.lower() for w in nw[:len(pw)]] == [w.lower() for w in pw]:
            text = " ".join(nw)
        else:
            text = (shown + " " + last).strip()
text = " ".join(text.split())
if len(text) > 480:
    text = text[-480:]
    cut = text.find(" ")
    if 0 < cut < 48:
        text = text[cut + 1:]
if text:
    payload = json.dumps({"text": text, "at_ms": int(time.time() * 1000)})
    path = os.environ["PREVIEW_OUT"]
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(payload + "\n")
        handle.flush()
        os.fsync(handle.fileno())
print(text)
PY
)
    if [ -n "$next" ]; then
      shown=$next
    fi
  fi

  bytes=$(stat -c %s "$raw" 2>/dev/null || echo 0)
  # First reading just under half a second in, then again as soon
  # as a tenth of a second of new audio is waiting.
  ready=$((16000 * 2 * 4 / 10))
  step=$((16000 * 2 / 10))
  if [ -z "$job_pid" ] && [ "$bytes" -ge "$ready" ] && [ $((bytes - last_bytes)) -ge "$step" ]; then
    last_bytes=$bytes
    (
      python3 - "$raw" "$wav" "$flag" << 'PY'
import sys, wave
raw, wav, flag = sys.argv[1], sys.argv[2], sys.argv[3]
window = 16000 * 2 * 4
with open(raw, "rb") as handle:
    handle.seek(0, 2)
    size = handle.tell()
    start = 0
    if size > window:
        start = size - window
        start -= start % 2
    handle.seek(start)
    data = handle.read()
with wave.open(wav, "wb") as out:
    out.setnchannels(1)
    out.setsampwidth(2)
    out.setframerate(16000)
    out.writeframes(data)
with open(flag, "w", encoding="utf-8") as handle:
    handle.write("1\n" if start == 0 else "0\n")
PY
      # tiny.en is only this on-screen reading. The daemon still types
      # the finished phrase with the configured model. Without tiny.en,
      # the reading uses that configured model instead.
      model_dir="${XDG_DATA_HOME:-$HOME/.local/share}/voxtype/models"
      if [ -f "$model_dir/ggml-tiny.en.bin" ]; then
        voxtype --model tiny.en --threads 4 transcribe "$wav" > "$log" 2>/dev/null
      else
        voxtype --threads 4 transcribe "$wav" > "$log" 2>/dev/null
      fi
    ) &
    job_pid=$!
  fi
  sleep 0.05
done

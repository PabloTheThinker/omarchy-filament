import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "Config.js" as Config

// Live dictation surface.
//
// One card, bottom centre, only while a dictation is in flight and for a
// moment after it lands. A hairline trace follows the microphone,
// read from voxtype-audio-bridge. The words are a local
// reading of that same take: they appear on the card and are never typed.
// The card does not start a recording. Enter, on the key or the button,
// ends the take. Voxtype then types the words into the focused field.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"
  readonly property string statePath: runtimeDir + "/voxtype/state"
  readonly property string previewPath: runtimeDir + "/omarchy-filament/preview.json"
  readonly property int maxSecs: Config.MAX_RECORD_SECS
  readonly property int waveN: 150
  // The shell stamps __sourceDir on third-party manifests. That is the
  // checkout path, so the script works on any machine.
  readonly property string scriptFile: {
    var raw = ""
    if (root.manifest && root.manifest.__sourceDir)
      raw = String(root.manifest.__sourceDir)
    if (raw.indexOf("file://") === 0)
      raw = raw.substring(7)
    // charAt, not endsWith: the shell's QML engine is not guaranteed to have it.
    if (raw.length > 0 && raw.charAt(raw.length - 1) === "/")
      raw = raw.substring(0, raw.length - 1)
    if (raw.length === 0)
      return ""
    return raw + "/live-preview.sh"
  }

  property string voiceState: "idle"
  readonly property bool recording: root.voiceState === "recording"
  readonly property bool transcribing: root.voiceState === "transcribing"
  readonly property bool live: root.recording || root.transcribing
  readonly property bool onScreen: root.live || root.holdingResult

  property int elapsedSec: 0
  property bool cardShown: false
  property bool holdingResult: false
  property string resultLabel: ""
  property string liveText: ""
  property double sessionMark: 0
  property var cols: []
  property real bucketPeak: 0
  property double bucketAt: 0
  property bool heardSpeech: false
  property bool showEnter: false
  property double lastVoiceAt: 0

  readonly property color bg: Commons.Color.popups.background
  readonly property color fg: Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property bool nearLimit: root.recording && root.elapsedSec > root.maxSecs * 0.9
  readonly property string caption: {
    if (root.holdingResult && !root.live) return root.resultLabel
    if (root.recording) return "Listening"
    return "Transcribing"
  }
  readonly property string shownText: {
    var n = root.liveText
    if (n.length <= 220) return n
    var tail = n.slice(n.length - 220)
    var cut = tail.indexOf(" ")
    return cut > 0 && cut < 40 ? tail.slice(cut + 1) : tail
  }

  function setState(value) {
    var prev = root.voiceState
    var next = String(value || "").trim()
    if (next === "streaming") next = "recording"
    if (next !== "recording" && next !== "transcribing") next = "idle"
    if (next === prev) return
    if (next === "recording") {
      root.elapsedSec = 0
      root.liveText = ""
      root.sessionMark = Date.now()
      root.resetWave()
      root.holdingResult = false
      root.resultLabel = ""
      root.heardSpeech = false
      root.showEnter = false
      root.lastVoiceAt = 0
      resultTimer.stop()
      root.armEnterKey()
    }
    root.voiceState = next
    if (prev === "recording" && next !== "recording") root.disarmEnterKey()
    if (prev !== "idle" && next === "idle") root.beginResult()
  }

  // Enter is taken only while a take is open, then given back. The handle
  // stays disabled so other Return bindings are left in place.
  function armEnterKey() {
    Quickshell.execDetached(["hyprctl", "eval",
      "if hl ~= nil and hl.dsp ~= nil then if _G.omarchy_filament_enter == nil or tostring(_G.omarchy_filament_enter) == 'HL.Keybind(expired)' then _G.omarchy_filament_enter = hl.bind('RETURN', hl.dsp.exec_cmd('voxtype record stop'), { description = 'Finish the take' }) end _G.omarchy_filament_enter:set_enabled(true) end"])
  }

  function disarmEnterKey() {
    Quickshell.execDetached(["hyprctl", "eval",
      "if _G.omarchy_filament_enter ~= nil and tostring(_G.omarchy_filament_enter) ~= 'HL.Keybind(expired)' then _G.omarchy_filament_enter:set_enabled(false) end"])
  }

  function beginTranscribe() {
    if (!root.recording) return
    root.showEnter = false
    console.log("filament transcribe")
    Quickshell.execDetached(["voxtype", "record", "stop"])
  }

  function fmt(sec) {
    var s = Math.max(0, Math.min(root.maxSecs, Math.round(sec)))
    var m = Math.floor(s / 60)
    var r = s % 60
    return String(m) + ":" + (r < 10 ? "0" : "") + String(r)
  }

  function resetWave() {
    var cols = []
    var i
    for (i = 0; i < root.waveN; i++) cols.push(0)
    root.cols = cols
    root.bucketPeak = 0
    root.bucketAt = 0
    wave.requestPaint()
  }

  // Speech is a small slice of full scale. A log curve keeps a quiet
  // voice short and leaves the top of the card for a raised voice.
  function shape(linear) {
    var x = Math.max(0, Number(linear) || 0)
    if (x < 0.004) return 0
    var n = Math.log(x / 0.004) / Math.log(62.5)
    if (n <= 0) return 0
    if (n >= 1) return 1
    return Math.pow(n, 1.2)
  }

  function pushFrame(peak, rms, vad) {
    var now = Date.now()
    var p = Number(peak) || 0
    var r = Number(rms) || 0
    if (p < 0.0016 && r < 0.001) {
      p = 0
      r = 0
    }
    // Peak carries the consonants. The body keeps a vowel from
    // pinning every stroke at the ceiling.
    var s = root.shape(p * 0.42 + r * 1.15)
    if (vad) s = Math.min(1, s * 1.04)
    var speaking = (vad && p >= 0.01) || p >= 0.03 || r >= 0.015
    if (speaking) {
      root.lastVoiceAt = now
      root.heardSpeech = true
      if (root.showEnter) root.showEnter = false
    }
    if (root.bucketAt === 0) root.bucketAt = now
    if (s > root.bucketPeak) root.bucketPeak = s
    if (now - root.bucketAt < 8) return
    var cols = root.cols && root.cols.length === root.waveN ? root.cols.slice() : []
    if (cols.length !== root.waveN) {
      var i
      cols = []
      for (i = 0; i < root.waveN; i++) cols.push(0)
    }
    cols.shift()
    cols.push(root.bucketPeak)
    root.cols = cols
    root.bucketPeak = 0
    root.bucketAt = now
    wave.requestPaint()
  }

  function takePreview(raw) {
    var obj = null
    try { obj = JSON.parse(String(raw || "")) } catch (e) { return }
    if (!obj || typeof obj.text !== "string") return
    var at = Number(obj.at_ms || 0)
    if (!(at >= root.sessionMark - 400)) return
    var n = obj.text.replace(/\s+/g, " ").trim()
    if (!n) return
    if (!(root.recording || root.transcribing || root.holdingResult)) return
    root.liveText = n
    if (root.holdingResult) {
      resultTimer.interval = 2800
      resultTimer.restart()
    }
  }

  function takeJournal(line) {
    var s = String(line || "")
    var mark = "Transcribed: \""
    var i = s.lastIndexOf(mark)
    if (i < 0) return
    var raw = s.slice(i + mark.length)
    if (raw.charAt(raw.length - 1) === "\"") raw = raw.slice(0, raw.length - 1)
    raw = raw.replace(/\\"/g, "\"").replace(/\\n/g, " ").replace(/\s+/g, " ").trim()
    if (!raw) return
    if (!(root.recording || root.transcribing || root.holdingResult)) return
    root.liveText = raw
    if (root.holdingResult) {
      resultTimer.interval = 2800
      resultTimer.restart()
    }
  }

  function applyOutcome(raw) {
    var obj = null
    try { obj = JSON.parse(String(raw || "")) } catch (e) { return false }
    if (!obj) return false
    var age = Date.now() - Number(obj.at_ms || 0)
    if (!(age >= -2000 && age < 8000)) return false
    if (obj.outcome === "ok" && Number(obj.chars) > 0) root.resultLabel = "Sent"
    else if (Number(obj.chars) === 0) {
      root.liveText = ""
      root.resultLabel = "No speech"
    } else root.resultLabel = "Not sent"
    return true
  }

  function beginResult() {
    root.resultLabel = ""
    if (!root.applyOutcome(outcomeView.text())) return
    root.holdingResult = true
    resultTimer.interval = root.liveText ? 2800 : 1100
    resultTimer.restart()
  }

  FileView {
    id: stateView
    path: root.statePath
    watchChanges: true
    printErrors: false
    onLoaded: root.setState(text())
    onFileChanged: reload()
    onLoadFailed: root.setState("idle")
  }

  FileView {
    id: outcomeView
    path: root.runtimeDir + "/voxtype/outcome.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      if (root.holdingResult) root.applyOutcome(text())
    }
    onFileChanged: reload()
  }

  FileView {
    id: previewView
    path: root.previewPath
    watchChanges: true
    printErrors: false
    onLoaded: root.takePreview(text())
    onFileChanged: reload()
  }

  Process {
    id: bridge
    command: ["voxtype-audio-bridge"]
    running: false
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) {
        var obj = null
        try { obj = JSON.parse(String(line || "").trim()) } catch (e) { return }
        if (!obj || typeof obj.peak !== "number") return
        if (!root.recording) return
        var rms = typeof obj.rms === "number" ? obj.rms : 0
        var vad = obj.vad === 1 || obj.vad === true
        root.pushFrame(obj.peak, rms, vad)
      }
    }
    onRunningChanged: {
      if (!bridge.running && root.recording) bridgeRetry.restart()
    }
  }

  Process {
    id: preview
    command: ["bash", root.scriptFile]
    running: false
    stderr: SplitParser {
      splitMarker: "\n"
      onRead: function(line) {
        var msg = String(line || "").trim()
        if (msg !== "") console.log("filament preview:", msg)
      }
    }
    onRunningChanged: {
      if (!preview.running && root.recording && root.scriptFile.length > 0)
        previewRetry.restart()
    }
  }

  Process {
    id: journal
    command: ["stdbuf", "-oL", "journalctl", "--user", "-u", "voxtype.service", "-f", "-n", "0", "-o", "cat"]
    running: root.onScreen
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) { root.takeJournal(line) }
    }
  }

  Timer {
    id: bridgeRetry
    interval: 900
    onTriggered: {
      if (root.recording && !bridge.running) bridge.running = true
    }
  }

  Timer {
    id: previewRetry
    interval: 1500
    onTriggered: {
      if (root.recording && root.scriptFile.length > 0 && !preview.running)
        preview.running = true
    }
  }

  Timer {
    id: previewPoll
    interval: 100
    repeat: true
    running: root.recording || root.transcribing
    onTriggered: previewView.reload()
  }

  onScriptFileChanged: {
    if (root.recording && root.scriptFile.length > 0 && !preview.running)
      preview.running = true
  }

  onRecordingChanged: {
    bridgeRetry.stop()
    previewRetry.stop()
    bridge.running = root.recording
    // An empty path would launch `bash ""` and never recover.
    preview.running = root.recording && root.scriptFile.length > 0
    if (!root.recording) wave.requestPaint()
  }

  Timer {
    interval: 32
    repeat: true
    running: root.recording
    onTriggered: wave.requestPaint()
  }

  Timer {
    interval: 100
    repeat: true
    running: root.recording && root.heardSpeech && !root.showEnter
    onTriggered: {
      if (Date.now() - root.lastVoiceAt >= 2000) root.showEnter = true
    }
  }



  Timer {
    id: tick
    interval: 1000
    repeat: true
    running: root.recording
    onTriggered: root.elapsedSec++
  }

  Timer {
    id: resultTimer
    interval: 900
    onTriggered: root.holdingResult = false
  }

  Timer {
    id: leaveTimer
    interval: 180
    onTriggered: root.cardShown = false
  }

  onOnScreenChanged: {
    if (root.onScreen) {
      leaveTimer.stop()
      root.cardShown = true
    } else if (root.cardShown) {
      leaveTimer.start()
    }
  }

  Component.onCompleted: {
    root.resetWave()
    root.disarmEnterKey()
    console.log("filament card ready", root.scriptFile)
  }

  PanelWindow {
    id: voiceWindow
    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: root.cardShown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore

    WlrLayershell.namespace: "omarchy-filament"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors { top: true; bottom: true; left: true; right: true }
    mask: Region { item: card }

    Rectangle {
      id: card
      width: Style.space(520)
      height: column.implicitHeight + Style.space(28)
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(48)
      radius: Math.max(12, Style.cornerRadius)
      color: root.bg
      border.width: 1
      border.color: root.recording
        ? Util.alpha(root.nearLimit ? root.urgent : root.accent, 0.72)
        : Util.alpha(root.fg, 0.12)
      opacity: root.onScreen ? 1 : 0
      scale: root.onScreen ? 1 : 0.97

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }
      Behavior on height {
        NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(160)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: Style.space(18)
        anchors.rightMargin: Style.space(18)
        anchors.topMargin: Style.space(14)
        spacing: Style.space(8)

        Item {
          width: parent.width
          height: captionText.implicitHeight

          Text {
            id: captionText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.caption
            color: Util.alpha(root.fg, root.liveText !== "" ? 0.62 : 1)
            font.family: Style.font.family
            font.pixelSize: root.liveText !== "" ? Style.font.bodySmall : Style.font.subtitle
            font.letterSpacing: 0.4
          }

          Text {
            anchors.right: parent.right
            anchors.baseline: captionText.baseline
            visible: root.recording
            textFormat: Text.PlainText
            text: root.fmt(root.elapsedSec)
            color: root.nearLimit ? root.urgent : Util.alpha(root.fg, 0.72)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.6
          }
        }

        Item {
          id: plot
          width: parent.width
          height: Style.space(84)
          visible: root.live

          Canvas {
            id: wave
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: requestPaint()
            onPaint: {
              var ctx = getContext("2d")
              var w = width
              var h = height
              ctx.clearRect(0, 0, w, h)
              var cols = root.cols
              var n = cols ? cols.length : 0
              if (n < 2 || w < 2 || h < 2) return
              var mid = Math.round(h * 0.5)
              var amp = h * 0.48
              var tint = root.recording ? root.accent : root.fg
              var live = root.recording ? 1 : 0.45
              var step = 3
              var span = step * (n - 1) + 1
              var x0 = Math.round((w - span) / 2)
              var i
              for (i = 0; i < n; i++) {
                var level = Math.max(0, Math.min(1, cols[i]))
                var age = i / (n - 1)
                var fade = (0.55 + 0.45 * age) * live
                var x = x0 + i * step
                if (x < 0 || x >= w) continue
                if (level < 0.05) {
                  ctx.fillStyle = Qt.rgba(tint.r, tint.g, tint.b, 0.7 * fade)
                  ctx.fillRect(x, mid, 1, 1)
                  continue
                }
                var half = Math.max(1, Math.round(level * amp))
                ctx.fillStyle = Qt.rgba(0.94, 0.96, 1, fade)
                ctx.fillRect(x, mid - half, 1, half * 2)
              }
            }
          }
        }

        Item {
          id: line
          width: parent.width
          height: root.shownText !== "" ? words.implicitHeight : (root.recording ? Style.space(22) : 0)
          visible: height > 0

          Rectangle {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: Style.space(16)
            radius: 1
            visible: root.recording && root.shownText === ""
            color: root.accent
          }

          Text {
            id: words
            width: parent.width
            anchors.left: parent.left
            anchors.top: parent.top
            visible: root.shownText !== ""
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideLeft
            text: root.shownText
            color: root.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.letterSpacing: 0.1
          }
        }

        Item {
          id: enterRow
          width: parent.width
          height: root.showEnter && root.recording ? enterKey.height : 0
          opacity: root.showEnter && root.recording ? 1 : 0
          visible: height > 0
          clip: true

          Behavior on opacity {
            NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
          }
          Behavior on height {
            NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
          }

          Rectangle {
            id: enterKey
            anchors.right: parent.right
            anchors.top: parent.top
            width: enterMark.implicitWidth + enterLabel.implicitWidth + Style.space(28)
            height: Style.space(32)
            radius: Math.max(8, Style.cornerRadius)
            color: Util.alpha(root.accent, 0.16)
            border.width: 1
            border.color: Util.alpha(root.accent, 0.8)

            Row {
              anchors.centerIn: parent
              spacing: Style.space(6)

              Text {
                id: enterMark
                textFormat: Text.PlainText
                text: "\u21b5"
                color: root.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              Text {
                id: enterLabel
                textFormat: Text.PlainText
                text: "Enter"
                color: root.fg
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 0.6
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.beginTranscribe()
            }
          }
        }
      }
    }
  }
}

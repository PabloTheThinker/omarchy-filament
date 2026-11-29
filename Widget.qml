import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Config.js" as Config

// Bar icon and the small control card.
//
// Left click toggles a recording. Right click opens the card. The daemon
// is Voxtype; this widget only reads its state file and sends the same
// `voxtype record` commands the keybindings use.
Panel {
  id: root
  moduleName: "io.github.pablothethinker.filament"
  ipcTarget: "io.github.pablothethinker.filament"

  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"
  readonly property string statePath: runtimeDir + "/voxtype/state"

  property string voiceState: "idle"
  readonly property bool recording: root.voiceState === "recording"
  readonly property bool transcribing: root.voiceState === "transcribing"
  readonly property bool active: root.recording || root.transcribing

  property int elapsedSec: 0

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property string glyph: "󰍬"
  readonly property string sideLabel: root.recording ? root.fmt(root.elapsedSec)
    : (root.transcribing ? "···" : "")

  readonly property string stateWord: root.recording ? "Listening"
    : (root.transcribing ? "Transcribing" : "Ready")

  function fmt(sec) {
    var s = Math.max(0, Math.min(Config.MAX_RECORD_SECS, Math.round(sec)))
    var m = Math.floor(s / 60)
    var r = s % 60
    return String(m) + ":" + (r < 10 ? "0" : "") + String(r)
  }

  function setState(value) {
    var next = String(value || "").trim()
    if (next === "streaming") next = "recording"
    if (next !== "recording" && next !== "transcribing") next = "idle"
    if (next === root.voiceState) return
    if (next === "recording") root.elapsedSec = 0
    root.voiceState = next
  }

  function toggleDictation() {
    // --no-osd keeps Voxtype's own overlay off for this take and does not
    // write the user's config. Omarchy's Alt+Space key does not pass it.
    Quickshell.execDetached(["voxtype", "record", "toggle", "--no-osd"])
  }

  function cancelDictation() {
    Quickshell.execDetached(["voxtype", "record", "cancel"])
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

  Timer {
    id: tick
    interval: 1000
    repeat: true
    running: root.recording
    onTriggered: root.elapsedSec++
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyph
    foreground: root.recording ? root.accent : root.foreground
    useActiveColor: false
    active: root.active
    slotSize: root.sideLabel !== "" && "labelText" in button
      ? Style.bar.iconSlot * 2.1 : Style.bar.iconSlot
    tooltipText: root.stateWord
      + (root.recording ? " " + root.fmt(root.elapsedSec) : "")
      + "\nClick to speak · right-click for controls"

    readonly property bool hasLabel: "labelText" in button
    Component.onCompleted: {
      if (hasLabel) button.labelText = Qt.binding(function() { return root.sideLabel }) // qmllint disable missing-property
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggleDictation()
      else if (mouseButton === Qt.RightButton) root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(248))
    contentHeight: panel.fittedContentHeight(body.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTextKey: function(t) {
        if (t === "d" || t === "D") {
          root.toggleDictation()
          root.close()
        }
      }
    }

    Flickable {
      anchors.fill: parent
      contentWidth: width
      contentHeight: body.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      interactive: contentHeight > height

      Column {
        id: body
        width: parent.width
        spacing: Style.space(14)

        Column {
          width: parent.width
          spacing: Style.space(2)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "Filament"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.letterSpacing: 0.3
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.recording ? root.fmt(root.elapsedSec) : root.stateWord
            color: root.recording ? root.accent : Util.alpha(root.foreground, 0.55)
            font.family: root.fontFamily
            font.pixelSize: root.recording ? Style.font.heading : Style.font.bodySmall
            font.letterSpacing: root.recording ? 0.8 : 0
          }
        }

        Button {
          width: parent.width
          enabled: !root.transcribing
          text: root.transcribing ? "Transcribing"
            : (root.recording ? "Stop and send" : "Start")
          bordered: true
          onClicked: {
            root.toggleDictation()
            root.close()
          }
        }

        Button {
          id: cancelButton
          width: parent.width
          visible: root.active
          text: "Cancel"
          bordered: false
          onClicked: {
            root.cancelDictation()
            root.close()
          }
        }
      }
    }
  }
}

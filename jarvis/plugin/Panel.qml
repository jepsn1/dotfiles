import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Jarvis voice assistant (dotfiles/jarvis).
// Bar icon = Jarvis state (idle / listening / transcribing / thinking / speaking).
// While you talk, a passive card (no focus grab) pops from the icon with what it heard
// and what Jarvis said. Click the icon for the full panel: conversation with expandable
// detail, worker sessions and their state. Data: status.sh (local files, herdr, TTS server).
Panel {
  id: root
  moduleName: "jepsn.jarvis"
  ipcTarget: "jepsn.jarvis"
  manageIpc: false

  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "")).replace(/\/$/, "")
  readonly property string talkCmd: Quickshell.env("HOME") + "/.local/bin/jarvis-talk"
  readonly property string focusCmd: Quickshell.env("HOME") + "/.local/bin/jarvis-focus"

  property string jstate: "idle"
  property bool speaking: false
  property bool up: false
  property var log: []
  property string statusLine: ""  // what Jarvis is doing right now (spoken status line)
  property var workers: []
  property var offline: []  // saved herdr SSH machines that didn't answer
  property var expanded: ({})
  property bool liveOpen: false
  readonly property bool onFocusedMonitor: {
    var w = button.QsWindow.window
    var f = Hyprland.focusedMonitor
    return !f || !w || !w.screen || w.screen.name === f.name
  }

  readonly property bool active: jstate !== "idle" || speaking
  readonly property string phase: speaking ? "speaking" : jstate
  readonly property var lastUser: lastOf("user")
  readonly property var lastJarvis: lastOf("jarvis")
  readonly property int busyWorkers: workers.filter(function(w) { return w.status === "working" }).length
  readonly property int blockedWorkers: workers.filter(function(w) { return w.status === "blocked" }).length

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function clip(s, n) {
    s = String(s === undefined || s === null ? "" : s).replace(/[\u0000-\u0008\u000b-\u001f\u007f]+/g, " ")
    return s.length > n ? s.slice(0, n - 1) + "…" : s
  }
  function lastOf(role) {
    for (var i = log.length - 1; i >= 0; i--) if (log[i].role === role) return log[i]
    return null
  }
  function glyph(p) {
    if (!up) return "󰚌"
    return ({ listening: "󰍬", transcribing: "󰔟", thinking: "󰔟", speaking: "󰕾" })[p] || "󰚩"
  }
  function phaseText(p) {
    if (!up) return strings.t("state.down")
    return strings.t("state." + (["listening", "transcribing", "thinking", "speaking"].indexOf(p) >= 0 ? p : "idle"))
  }
  function statusColor(s) { return s === "blocked" ? root.urgent : (s === "working" ? root.foreground : root.dim) }

  function refresh() {
    if (poll.running) return
    poll.command = ["bash", root.pluginDir + "/status.sh"]
    poll.running = true
  }
  function apply(text) {
    var d
    try { d = JSON.parse(String(text || "").trim()) } catch (e) { return }
    if (!d || typeof d !== "object") return
    jstate = clip(d.state, 20).trim() || "idle"
    speaking = d.speaking === true
    up = d.up === true
    statusLine = (d.status && typeof d.status === "object") ? clip(d.status.text, 160) : ""
    log = (Array.isArray(d.log) ? d.log : []).slice(-20).map(function(e) {
      return { role: e.role === "user" ? "user" : "jarvis", text: clip(e.text, 600), detail: clip(e.detail, 6000), ts: Number(e.ts) || 0 }
    })
    offline = (Array.isArray(d.machines) ? d.machines : []).slice(0, 10).map(function(m) { return clip(m.machine, 32) })
    workers = (Array.isArray(d.workers) ? d.workers : []).slice(0, 50).map(function(w) {
      return { machine: clip(w.machine, 32), name: clip(w.name, 32), status: clip(w.status, 16), cwd: clip(String(w.cwd || "").replace(/^\/home\/[^/]+/, "~"), 80) }
    })
  }
  function toggleDetail(ts) {
    var e = Object.assign({}, expanded)
    e[ts] = !e[ts]
    expanded = e
  }
  function talk() { Quickshell.execDetached([root.talkCmd]) }
  function focusWorker(w) {
    var cmd = [root.focusCmd, w.name]
    if (w.machine !== "") cmd.push(w.machine)
    Quickshell.execDetached(cmd)
    close()
  }
  function openDetail(entry) {
    if (entry) { var e = Object.assign({}, expanded); e[entry.ts] = true; expanded = e }
    liveOpen = false
    open()
  }
  readonly property bool lastHasDetail: lastJarvis !== null && lastJarvis.detail !== ""

  onActiveChanged: {
    if (active) { liveHide.stop(); if (!opened) liveOpen = true }
    else liveHide.restart()
  }
  onOpenedChanged: {
    if (opened) { liveOpen = false; refresh(); Qt.callLater(function() { keyCatcher.forceActiveFocus() }) }
  }
  Component.onCompleted: refresh()

  Process {
    id: poll
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.apply(text) }
  }
  Timer {  // fast while something is happening or a panel is visible
    interval: (root.active || root.opened || root.liveOpen) ? 400 : 2000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }
  // Gone shortly after Jarvis stops talking (longer when there's a detail section to click);
  // a hovered card stays until the pointer leaves.
  Timer {
    id: liveHide
    interval: root.lastHasDetail ? 6000 : 2500
    onTriggered: { if (root.active) return; if (live.containsMouse) restart(); else root.liveOpen = false }
  }

  // Every bar instance (one per monitor) reacts at once when the scripts write state/log.
  FileView { path: Quickshell.env("HOME") + "/.cache/jarvis/state"; watchChanges: true; onFileChanged: root.refresh() }
  FileView { path: Quickshell.env("HOME") + "/.cache/jarvis/log.jsonl"; watchChanges: true; onFileChanged: root.refresh() }

  // omarchy-shell jepsn.jarvis toggle|refresh|live|status
  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.opened ? root.close() : root.open() }
    function refresh(): string { root.refresh(); return "ok" }
    function live(): string { root.refresh(); if (!root.opened) root.liveOpen = true; if (root.active) liveHide.stop(); else liveHide.restart(); return "ok" }
    function status(): string {
      return JSON.stringify({ state: root.jstate, speaking: root.speaking, up: root.up, workers: root.workers.length, log: root.log.length })
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyph(root.phase)
    labelText: root.blockedWorkers > 0 ? "!" : (root.busyWorkers > 0 ? String(root.busyWorkers) : "")
    active: root.active || root.blockedWorkers > 0
    tooltipText: (root.opened || root.liveOpen) ? "" : strings.t("tooltip")
    onPressed: function(b) {
      if (b === Qt.MiddleButton || b === Qt.RightButton) root.talk()
      else { root.liveOpen = false; root.opened ? root.close() : root.open() }
    }
  }

  // Far-right anchor: PopupCard clamps to the screen edge, so the live card lines up
  // with the right margin (where notifications appear) instead of under the bar icon.
  Item { id: rightEdge; x: 100000; width: 1; height: button.height }

  // ── Live card: passive, appears while talking, gone a few seconds after Jarvis finishes ──
  PopupCard {
    id: live
    anchorItem: rightEdge
    owner: root
    bar: root.bar
    triggerMode: "hover"
    // Only on the focused monitor, like Omarchy's notifications (each monitor has its own bar).
    // Never over another bar popup (audio controls etc.): the card yields while one is open,
    // and closes the moment one opens after it. The shell tracks a single active popout.
    readonly property bool otherPopupOpen: !!root.bar && !!root.bar.activePopout && root.bar.activePopout !== root
    open: root.liveOpen && !root.opened && root.onFocusedMonitor && !otherPopupOpen
    contentWidth: live.fittedContentWidth(Style.space(380))
    contentHeight: live.fittedContentHeight(liveCol.implicitHeight)

    Column {
      id: liveCol
      anchors.fill: parent
      spacing: Style.space(8)

      PlainLine { text: root.glyph(root.phase) + "  " + root.phaseText(root.phase); font.bold: true; color: root.active ? root.foreground : root.dim }
      PlainLine {  // live status line: the same words just spoken aloud
        visible: root.statusLine !== "" && root.phase !== "listening" && root.phase !== "transcribing"
        width: parent.width
        text: root.statusLine
        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
        font.pixelSize: Style.font.bodySmall
      }
      PlainLine {
        visible: root.lastUser !== null && root.phase !== "listening" && root.phase !== "transcribing"
        width: parent.width
        text: strings.t("heard").arg(root.lastUser ? root.lastUser.text : "")
        color: root.dim
        wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
        font.pixelSize: Style.font.bodySmall
      }
      PlainLine {
        visible: root.lastJarvis !== null && root.lastUser !== null && root.lastJarvis.ts >= root.lastUser.ts
                 && (root.phase === "idle" || root.phase === "speaking")
        width: parent.width
        text: root.lastJarvis ? root.lastJarvis.text : ""
        wrapMode: Text.Wrap
      }
      PlainLine {
        visible: root.lastHasDetail && root.lastUser !== null && root.lastJarvis.ts >= root.lastUser.ts
                 && (root.phase === "idle" || root.phase === "speaking")
        text: "▸ " + strings.t("clickDetails")
        color: root.dim
        font.pixelSize: Style.font.caption
      }
    }
    MouseArea {  // whole card: open the panel with this answer expanded
      anchors.fill: liveCol
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openDetail(root.lastJarvis)
    }
    Text {  // dismiss (on top of the card's click area)
      anchors.top: parent.top
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: "✕"
      color: closeArea.containsMouse ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      MouseArea {
        id: closeArea
        anchors.fill: parent
        anchors.margins: -Style.space(6)
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { liveHide.stop(); root.liveOpen = false }
      }
    }
  }

  // ── Full panel ──
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(640))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t.toLowerCase() === "t") root.talk() }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        Component.onCompleted: contentY = Math.max(0, contentHeight - height)

        Column {
          id: column
          x: Style.space(2)
          width: flick.width - Style.space(4)
          spacing: Style.space(10)

          RowLayout {
            width: parent.width
            spacing: Style.space(8)
            PlainLine { text: root.glyph(root.phase); font.pixelSize: Style.font.display; Layout.alignment: Qt.AlignVCenter }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(2)
              PlainLine { text: "Jarvis"; font.pixelSize: Style.font.subtitle; font.bold: true }
              PlainLine {
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: root.dim
                font.pixelSize: Style.font.caption
                text: root.phaseText(root.phase) + " · " + strings.t("talkHint")
              }
            }
            PanelActionButton {
              iconText: "󰍬"
              tooltipText: strings.t("talk")
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.talk()
            }
          }

          PanelSeparator { foreground: root.foreground }

          // Workers
          PlainLine { text: strings.t("workers"); font.bold: true; font.pixelSize: Style.font.bodySmall; color: root.dim }
          PlainLine { visible: root.offline.length > 0; text: strings.t("offline").arg(root.offline.join(", ")); color: root.dim; font.pixelSize: Style.font.caption }
          PlainLine { visible: root.workers.length === 0; text: strings.t("noWorkers"); color: root.dim; font.pixelSize: Style.font.bodySmall }
          Repeater {
            model: root.workers
            Item {
              id: wrow
              required property var modelData
              width: column.width
              height: wline.implicitHeight + Style.space(6)
              Rectangle { anchors.fill: parent; radius: Style.space(4); color: root.foreground; opacity: wma.containsMouse ? 0.1 : 0 }
              RowLayout {
                id: wline
                anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)
                PlainLine { visible: wrow.modelData.machine !== ""; text: wrow.modelData.machine; color: root.dim; font.pixelSize: Style.font.caption }
                PlainLine { text: wrow.modelData.name; font.bold: true; font.pixelSize: Style.font.bodySmall }
                PlainLine { text: wrow.modelData.cwd; color: root.dim; font.pixelSize: Style.font.caption; elide: Text.ElideMiddle; Layout.fillWidth: true }
                PlainLine { text: wrow.modelData.status; color: root.statusColor(wrow.modelData.status); font.pixelSize: Style.font.caption; font.bold: wrow.modelData.status === "blocked" }
              }
              MouseArea { id: wma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.focusWorker(wrow.modelData) }
            }
          }

          PanelSeparator { foreground: root.foreground }

          // Conversation
          PlainLine { visible: root.log.length === 0; text: strings.t("empty"); color: root.dim }
          Repeater {
            model: root.log
            Column {
              required property var modelData
              width: column.width
              spacing: Style.space(4)
              readonly property bool hasDetail: modelData.role === "jarvis" && modelData.detail !== ""
              readonly property bool isOpen: root.expanded[modelData.ts] === true

              PlainLine {
                width: parent.width
                wrapMode: Text.Wrap
                text: (modelData.role === "user" ? "› " : "") + modelData.text
                color: modelData.role === "user" ? root.dim : root.foreground
                font.pixelSize: modelData.role === "user" ? Style.font.bodySmall : Style.font.body
              }
              PlainLine {
                visible: parent.hasDetail
                text: (parent.isOpen ? "▾ " : "▸ ") + strings.t("details")
                color: root.dim
                font.pixelSize: Style.font.caption
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleDetail(modelData.ts) }
              }
              PlainLine {
                visible: parent.hasDetail && parent.isOpen
                width: parent.width
                wrapMode: Text.Wrap
                text: modelData.detail
                color: root.dim
                font.family: "monospace"
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }
    }
  }

  component PlainLine: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
  }
}

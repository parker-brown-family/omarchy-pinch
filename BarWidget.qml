import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The settings for Pinch. It draws what `bin/pinch status` says and changes things with `bin/pinch set`,
// so a motion added to the motions folder shows up here, knobs and all, with no change to this file.
BarWidget {
  id: root
  moduleName: "brownfamilysports.pinch"
  implicitWidth: button.implicitWidth
  implicitHeight: barSize

  readonly property string tool: decodeURIComponent(Qt.resolvedUrl("bin/pinch").toString().replace(/^file:\/\//, ""))
  readonly property color ink: Commons.Color.popups.text
  readonly property string face: Style.font.family

  property bool popupOpen: false
  property string statusJson: ""           // the last thing `pinch status` said
  readonly property var info: { try { return JSON.parse(statusJson) } catch (e) { return null } }
  property var wanted: ({})                // what you just chose, shown until the next status agrees
  readonly property var motions: info ? info.motions : []
  readonly property var motion: motions.find(function(m) { return m.id === root.setting("motion") }) || null
  readonly property bool working: power.running
  readonly property string problem: {
    if (!info) return ""
    if (info.problem) return String(info.problem)
    if (info.live && info.live.error) return String(info.live.error)
    return info.broken.length ? String(info.broken[0].why) : ""
  }

  // One entry per line of the panel, top to bottom. Up and Down walk it.
  readonly property var sliders: {
    var out = [
      { key: "size", name: strings.t("size"), min: 40, max: 240, step: 5, unit: "px", fallback: 215 },
      { key: "ms", name: strings.t("time"), min: 80, max: 600, step: 10, unit: "ms", fallback: 360 }
    ]
    var knobs = motion ? motion.knobs : []
    for (var i = 0; i < knobs.length; i++) {
      var k = knobs[i]
      out.push({ key: motion.id + "." + k.id, name: k.name, min: k.min, max: k.max, step: k.step || (k.max - k.min) / 20, unit: "", fallback: k["default"] })
    }
    return out
  }
  readonly property var rows: ["on", "motion"].concat(sliders.map(function(s) { return s.key })).concat(["light"])
  property string row: "on"
  property bool cursorActive: false

  function close() { popupOpen = false; cursorActive = false; row = "on" }

  function setting(key, fallback) {
    if (wanted[key] !== undefined) return wanted[key]
    var v = info ? info.settings[key] : undefined
    return v === undefined ? fallback : v
  }

  function choose(key, value) {
    var w = Object.assign({}, wanted); w[key] = value; wanted = w
    var q = Object.assign({}, queue); q[key] = value; queue = q     // only the newest value of each is ever sent
    send()
  }
  property var queue: ({})
  function send() {
    if (setter.running) return
    var key = Object.keys(queue)[0]
    if (key === undefined) { refresh(); return }
    var q = Object.assign({}, queue), value = q[key]; delete q[key]; queue = q
    setter.command = [tool, "set", key, String(value)]
    setter.running = true
  }
  function switchPower() {
    if (working) return
    power.command = [tool, setting("on", false) ? "off" : "on"]
    power.running = true
  }
  function refresh() { if (!reader.running) reader.running = true }

  function move(d) { row = rows[Math.max(0, Math.min(rows.length - 1, rows.indexOf(row) + d))] }
  function nudge(d) {
    if (row === "motion") {
      var i = motions.findIndex(function(m) { return m.id === root.setting("motion") })
      if (motions.length) choose("motion", motions[(i + d + motions.length) % motions.length].id)
      return
    }
    for (var n = 0; n < sliders.length; n++) {
      var s = sliders[n]
      if (s.key === row) choose(s.key, Number(Math.max(s.min, Math.min(s.max, setting(s.key, s.fallback) + d * s.step)).toFixed(3)))
    }
  }
  function activate() {
    if (row === "on") switchPower()
    else if (row === "light") choose("light", !setting("light", true))
    else if (row === "motion") nudge(1)
  }

  function plain(s) { return String(s).replace(/[<>&]/g, "").slice(0, 160) }   // a motion names itself; keep it a name

  Component.onCompleted: starter.running = true

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: reader
    command: [root.tool, "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (text.length && text.length < 200000) root.statusJson = text
        if (!setter.running && !power.running && Object.keys(root.queue).length === 0) root.wanted = {}
      }
    }
  }
  Process { id: starter; command: [root.tool, "start"]; onExited: root.refresh() }
  Process { id: setter; onExited: root.send() }
  Process { id: power; onExited: root.refresh() }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰪽"
    opacity: root.setting("on", false) ? 1 : 0.55
    tooltipText: strings.t(root.setting("on", false) ? "tooltip.on" : "tooltip.off")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.switchPower()
      else root.popupOpen = !root.popupOpen
    }
  }

  KeyboardPanel {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: keys
    contentWidth: popup.fittedContentWidth(Style.space(400))
    contentHeight: popup.fittedContentHeight(panel.implicitHeight)
    onVisibleChanged: if (visible) { root.refresh(); root.cursorActive = true }

    Item {
      anchors.fill: parent

      PanelKeyCatcher {
        id: keys
        anchors.fill: parent
        onMoveRequested: function(dx, dy) { if (dy !== 0) root.move(dy); else if (dx !== 0) root.nudge(dx) }
        onActivateRequested: root.activate()
        onCloseRequested: root.close()
        onTabRequested: function(direction) { root.move(direction) }
      }

      Column {
        id: panel
        width: parent.width
        spacing: Style.space(14)

        Item {
          width: parent.width
          height: Math.max(words.height, flip.height)

          Column {
            id: words
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            Text { textFormat: Text.PlainText; text: strings.t("title"); color: root.ink; font.family: root.face; font.pixelSize: Style.font.subtitle; font.bold: true }
            Text { textFormat: Text.PlainText; text: root.working ? strings.t("working") : strings.t("hint"); color: Qt.darker(root.ink, 1.4); font.family: root.face; font.pixelSize: Style.font.caption }
          }
          ToggleSwitch {
            id: flip
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            checked: root.working ? !root.setting("on", false) : root.setting("on", false)
            busy: root.working
            hasCursor: root.cursorActive && root.row === "on"
            onToggled: root.switchPower()
          }
        }

        Text {
          visible: root.problem !== ""
          width: parent.width
          wrapMode: Text.Wrap
          textFormat: Text.PlainText
          text: root.problem.slice(0, 400)
          color: Commons.Color.urgent
          font.family: root.face
          font.pixelSize: Style.font.caption
        }

        Column {
          width: parent.width
          spacing: Style.space(6)

          PanelSectionHeader { text: strings.t("motion"); foreground: root.ink; fontFamily: root.face }
          Flow {
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: root.motions
              Button {
                required property var modelData
                text: root.plain(modelData.name)
                fontFamily: root.face
                foreground: root.ink
                bordered: true
                selected: root.setting("motion") === modelData.id
                hasCursor: root.cursorActive && root.row === "motion" && selected
                onClicked: { root.row = "motion"; root.choose("motion", modelData.id) }
              }
            }
          }
          Text {
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: root.motion ? root.plain(root.motion.about) : ""
            color: Qt.darker(root.ink, 1.4)
            font.family: root.face
            font.pixelSize: Style.font.caption
          }
        }

        Column {
          width: parent.width
          Repeater {
            model: root.sliders
            Item {
              id: line
              required property var modelData
              readonly property real held: root.setting(modelData.key, modelData.fallback)
              readonly property bool hot: root.cursorActive && root.row === modelData.key
              width: parent.width
              height: Math.max(Style.space(30), slider.implicitHeight)

              Text {
                id: name
                width: Style.space(70)
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.plain(line.modelData.name)
                color: line.hot ? Style.hoverStateColor(root.ink, Commons.Color.accent) : root.ink
                font.family: root.face
                font.pixelSize: Style.font.body
              }
              PanelSlider {
                id: slider
                anchors.left: name.right
                anchors.right: amount.left
                anchors.leftMargin: Style.spacing.md
                anchors.rightMargin: Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                bar: root.bar
                minimum: line.modelData.min
                maximum: line.modelData.max
                step: line.modelData.step
                value: line.held
                onReleased: function(v) {
                  var s = line.modelData.step
                  root.row = line.modelData.key
                  root.choose(line.modelData.key, Number((Math.round(v / s) * s).toFixed(3)))
                }
              }
              Text {
                id: amount
                width: Style.space(58)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: {
                  var s = line.modelData, v = slider.dragging ? Math.round(slider.liveValue / s.step) * s.step : line.held
                  var n = Commons.I18n.formatNumber(v, s.step < 0.1 ? 2 : s.step < 1 ? 1 : 0)
                  return s.unit ? strings.t(s.unit).arg(n) : n
                }
                color: root.ink
                font.family: root.face
                font.pixelSize: Style.font.body
              }
            }
          }
        }

        Toggle {
          width: parent.width
          label: strings.t("light")
          foreground: root.ink
          fontFamily: root.face
          titleSize: Style.font.body
          checked: root.setting("light", true)
          hasCursor: root.cursorActive && root.row === "light"
          onClicked: { root.row = "light"; root.choose("light", !root.setting("light", true)) }
        }
      }
    }
  }
}

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Bar button plus a popout listing every input device Hyprland has bound, with
// a switch on each row.
//
// All of the real work happens in bin/omarchy-input-devices, which takes a
// device away by holding an exclusive evdev grab on it rather than by editing
// Hyprland's config -- config-based disabling is a one-way door that only a
// hotplug undoes. This file renders what the script reports and hands clicks
// back to it.
Panel {
  id: root
  moduleName: "io.github.luizgustavojunqueira.input-devices"
  ipcTarget: "io.github.luizgustavojunqueira.input-devices"

  property var devices: []
  property string errorText: ""
  property string pendingDevice: ""
  property bool loaded: false
  property int cursorIndex: -1
  property bool cursorActive: false

  // `bar` is injected by the bar host a tick after this component is built, so
  // everything that paints goes through these rather than dereferencing it.
  readonly property color fg: bar ? bar.foreground : Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool showSystem: setting("showSystemDevices", false) === true
  readonly property bool persistSessions: setting("persistAcrossSessions", true) === true
  readonly property var deviceGroups: Model.groups(devices, showSystem)
  readonly property var rows: Model.flatten(deviceGroups)
  readonly property int disabledCount: Model.disabledCount(devices)
  readonly property int systemCount: Model.systemCount(devices)

  // The helper ships inside the plugin directory, so the plugin stays
  // relocatable — clone it anywhere and the button still finds its backend.
  readonly property string helper: String(Qt.resolvedUrl("bin/omarchy-input-devices")).replace(/^file:\/\//, "")

  function refresh() {
    if (listProc.running) return
    listProc.command = [root.helper, "list"]
    listProc.running = true
  }

  function applyResult(raw) {
    var parsed = null
    try {
      parsed = JSON.parse(String(raw || ""))
    } catch (e) {
      root.errorText = "Could not read the device list"
      root.pendingDevice = ""
      return
    }
    if (parsed && parsed.devices) root.devices = parsed.devices
    root.loaded = true
    root.pendingDevice = ""
    root.errorText = parsed && parsed.ok === false ? String(parsed.error || "") : ""
  }

  function toggleDevice(device) {
    if (!device || root.pendingDevice !== "" || setProc.running) return
    if (Model.blockedReason(device) !== "") {
      root.errorText = Model.blockedReason(device)
      return
    }
    root.errorText = ""
    root.pendingDevice = device.id
    // Optimistic flip: spawning the holder and confirming its grab takes a
    // beat, and a switch that waits reads as a dead control. The script's
    // reply overwrites this.
    var next = []
    for (var i = 0; i < root.devices.length; i++) {
      var d = root.devices[i]
      next.push(d.id === device.id ? Object.assign({}, d, { enabled: !d.enabled }) : d)
    }
    root.devices = next
    setProc.command = [root.helper, "set", device.id, device.enabled ? "off" : "on"]
    setProc.running = true
  }

  function toggleShowSystem() {
    updateSetting({ showSystemDevices: !root.showSystem })
  }

  function togglePersist() {
    updateSetting({ persistAcrossSessions: !root.persistSessions })
  }

  function updateSetting(patch) {
    root.settings = Object.assign({}, root.settings, patch)
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  function moveCursor(delta) {
    if (!root.cursorActive) {
      root.cursorActive = true
      if (root.cursorIndex < 0) root.cursorIndex = 0
      return
    }
    var count = root.rows.length
    if (count === 0) return
    root.cursorIndex = (root.cursorIndex + delta + count) % count
  }

  function activateCursor() {
    if (!root.cursorActive) return
    if (root.cursorIndex < 0 || root.cursorIndex >= root.rows.length) return
    root.toggleDevice(root.rows[root.cursorIndex])
  }

  onOpenedChanged: {
    if (opened) {
      root.errorText = ""
      root.cursorActive = false
      root.cursorIndex = -1
      root.refresh()
    }
  }

  // Grabs live in processes, not in a config file, so every session starts with
  // nothing held. What happens next is the user's call: `sync` re-applies what
  // was switched off last time (subject to the same guard), `reset` declares
  // the slate clean. Either way the answer is the device list the bar counts.
  Component.onCompleted: {
    listProc.command = [root.helper, root.persistSessions ? "sync" : "reset"]
    listProc.running = true
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Process {
    id: listProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyResult(text) }
  }

  Process {
    id: setProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyResult(text) }
    onExited: root.pendingDevice = ""
  }

  // Devices come and go — a Bluetooth keyboard wakes up, a dongle is pulled.
  // Poll only while the panel is open; a closed panel has nothing to show.
  Timer {
    interval: 3000
    running: root.opened
    repeat: true
    onTriggered: if (!setProc.running) root.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.disabledCount > 0 ? "󰌌 " + root.disabledCount : "󰌌"
    slotSize: Style.bar.iconSlot * (root.disabledCount > 0 && !vertical ? 1.6 : 1)
    tooltipText: root.disabledCount > 0
      ? root.disabledCount + " input device" + (root.disabledCount === 1 ? "" : "s") + " disabled"
      : "Input devices"
    onPressed: function(b) {
      if (b === Qt.RightButton) root.toggleShowSystem()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { root.moveCursor(dy !== 0 ? dy : dx) }
      onActivateRequested: root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        // ---------- Hero ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

          Text {
            id: heroIcon
            text: "󰌌"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              text: "Input devices"
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            Text {
              text: root.loaded ? Model.summary(root.devices, root.showSystem).toUpperCase() : "READING DEVICES…"
              color: Qt.darker(root.fg, 1.4)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
              width: parent.width
            }
          }
        }

        // ---------- Error banner ----------
        // Sized only when there is something to say, so a refused toggle does
        // not leave a gap in the layout once it clears.
        Text {
          width: parent.width
          visible: root.errorText !== ""
          height: visible ? implicitHeight : 0
          text: root.errorText
          color: Color.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        // ---------- Device groups ----------
        Repeater {
          model: root.deviceGroups

          Column {
            required property var modelData
            required property int index

            width: column.width
            spacing: Style.space(8)

            PanelSeparator {
              foreground: root.fg
            }

            PanelSectionHeader {
              text: modelData.title
              foreground: root.fg
              fontFamily: root.fontFamily
            }

            Repeater {
              model: modelData.devices

              DeviceRow {
                required property var modelData
                device: modelData
                width: parent.width
              }
            }
          }
        }

        // ---------- Panel settings ----------
        PanelSeparator {
          foreground: root.fg
        }

        Column {
          width: parent.width
          spacing: Style.space(10)

          SettingRow {
            width: parent.width
            visible: root.systemCount > 0
            label: "Show " + root.systemCount + " system and virtual devices"
            checked: root.showSystem
            onToggled: root.toggleShowSystem()
          }

          SettingRow {
            width: parent.width
            label: "Keep devices switched off after a reboot"
            checked: root.persistSessions
            onToggled: root.togglePersist()
          }
        }
      }
    }
  }

  // A footer preference: caption on the left, a compact switch on the right.
  component SettingRow: Item {
    id: settingRow

    property string label: ""
    property bool checked: false
    signal toggled()

    implicitHeight: Math.max(settingLabel.implicitHeight, settingSwitch.implicitHeight)

    Text {
      id: settingLabel
      anchors.left: parent.left
      anchors.right: settingSwitch.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      text: settingRow.label
      color: Qt.darker(root.fg, 1.4)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    ToggleSwitch {
      id: settingSwitch
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: settingRow.checked
      foreground: root.fg
      trackHeight: Math.max(16, Math.round(Style.spacing.controlHeight * 0.42))
      onToggled: settingRow.toggled()
    }
  }

  // One device: kind glyph, name, where it is plugged in, and its switch.
  component DeviceRow: Item {
    id: row

    required property var device
    readonly property int rowIndex: root.rows.indexOf(device)
    readonly property bool hasCursor: root.cursorActive && root.cursorIndex === rowIndex
    readonly property string blockedReason: Model.blockedReason(device)
    readonly property bool blocked: blockedReason !== ""

    implicitHeight: Math.max(rowIcon.implicitHeight, rowLabels.implicitHeight, rowSwitch.implicitHeight)
    opacity: device.enabled ? 1.0 : 0.55

    Behavior on opacity { NumberAnimation { duration: 140 } }

    Text {
      id: rowIcon
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: Model.kindIcon(row.device)
      color: root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.title
    }

    Column {
      id: rowLabels
      anchors.left: rowIcon.right
      anchors.leftMargin: Style.space(12)
      anchors.right: rowSwitch.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)

      Text {
        text: Model.displayName(row.device)
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        elide: Text.ElideRight
        width: parent.width
      }

      Text {
        text: row.blocked
          ? Model.subtitle(row.device)
          : Model.busIcon(row.device) + "  " + Model.subtitle(row.device)
        color: Qt.darker(root.fg, 1.5)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        width: parent.width
      }

      // One kernel device can serve both a keyboard and a pointer, and a grab
      // takes the whole device. Say so before the click, not after.
      Text {
        visible: text !== ""
        height: visible ? implicitHeight : 0
        text: Model.warning(row.device)
        color: Color.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        width: parent.width
      }
    }

    ToggleSwitch {
      id: rowSwitch
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: row.device.enabled
      busy: root.pendingDevice === row.device.id || row.blocked
      hasCursor: row.hasCursor
      foreground: root.fg
      onToggled: root.toggleDevice(row.device)
      onHovered: function(isHovered) {
        if (isHovered) {
          root.cursorActive = true
          root.cursorIndex = row.rowIndex
        }
      }
    }

    MouseArea {
      anchors.fill: parent
      anchors.rightMargin: rowSwitch.width
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.toggleDevice(row.device)
      onContainsMouseChanged: {
        if (containsMouse) {
          root.cursorActive = true
          root.cursorIndex = row.rowIndex
        }
      }
    }
  }
}

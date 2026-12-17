import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

Ui.Panel {
  id: root
  moduleName: "io.github.sh1neinouzen86.waydroid"
  ipcTarget: moduleName
  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  property string page: "control"
  property bool sessionRunning: false
  property string ipAddress: ""
  property bool windowOpen: false
  property bool floatingEnabled: true
  property string windowPos: "right"
  property string sizePreset: "phone"
  property string barSection: "right"
  property string uiPreset: "samsung-dark"

  property string notice: ""
  property bool noticeError: false
  property string statusOutput: ""
  property string actionOutput: ""
  property bool statusOverflow: false

  readonly property string backendPath: Qt.resolvedUrl("backend.py").toString().replace(/^file:\/\//, "")
  readonly property bool busy: statusProcess.running || actionProcess.running
  readonly property color foreground: Commons.Color.popups.text
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property var positionOptions: [
    { id: "left", key: "posLeft" },
    { id: "center", key: "posCenter" },
    { id: "right", key: "posRight" },
    { id: "top-right", key: "posTopRight" },
    { id: "bottom-right", key: "posBottomRight" }
  ]

  readonly property var sizeOptions: [
    { id: "compact", key: "sizeCompact" },
    { id: "phone", key: "sizePhone" },
    { id: "tablet", key: "sizeTablet" }
  ]

  readonly property var barSectionOptions: [
    { id: "left", key: "barLeft" },
    { id: "centerBegin", key: "barCenterBegin" },
    { id: "centerEnd", key: "barCenterEnd" },
    { id: "right", key: "barRight" }
  ]

  readonly property var uiPresets: [
    { id: "xiaomi", label: "Xiaomi" },
    { id: "pixel", label: "Pixel" },
    { id: "samsung", label: "Samsung" },
    { id: "samsung-dark", label: "Samsung Dark" },
    { id: "oneplus", label: "OnePlus" },
    { id: "dex", label: "DeX" },
    { id: "nothing", label: "Nothing" },
    { id: "minimal", label: "Minimal" },
    { id: "lineage", label: "LineageOS" }
  ]

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function sanitizeText(value) {
    return String(value || "")
      .replace(/[\u0000-\u001F\u007F]/g, " ")
      .replace(/[<>]/g, "")
      .slice(0, 120)
  }

  function refresh() {
    if (statusProcess.running) return
    statusOutput = ""
    statusOverflow = false
    statusProcess.command = ["python3", backendPath, "status"]
    statusProcess.running = true
  }

  function runAction(args) {
    if (actionProcess.running) return
    actionOutput = ""
    notice = ""
    noticeError = false
    actionProcess.command = ["python3", backendPath].concat(args)
    actionProcess.running = true
  }

  onOpenedChanged: {
    if (opened) {
      refresh()
      Qt.callLater(function() { keys.forceActiveFocus() })
    }
  }

  Process {
    id: statusProcess
    stdout: SplitParser {
      onRead: function(line) {
        if (root.statusOutput.length + line.length > 65536) {
          root.statusOverflow = true
          return
        }
        root.statusOutput += line + "\n"
      }
    }
    onExited: function(code) {
      if (code !== 0 || root.statusOverflow) {
        root.notice = strings.t("loadError")
        root.noticeError = true
        return
      }
      try {
        var parsed = JSON.parse(root.statusOutput)
        root.sessionRunning = Boolean(parsed.running)
        root.ipAddress = root.sanitizeText(parsed.ip || "")
        root.windowOpen = Boolean(parsed.windowOpen)
        if (parsed.config) {
          root.floatingEnabled = Boolean(parsed.config.floating)
          root.windowPos = root.sanitizeText(parsed.config.windowPos || "right")
          root.sizePreset = root.sanitizeText(parsed.config.sizePreset || "phone")
          root.barSection = root.sanitizeText(parsed.config.barSection || "right")
          root.uiPreset = root.sanitizeText(parsed.config.uiPreset || "samsung-dark")
        }
      } catch (e) {
        root.notice = strings.t("loadError")
        root.noticeError = true
      }
      root.statusOutput = ""
    }
  }

  Process {
    id: actionProcess
    stdout: SplitParser {
      onRead: function(line) {
        if (root.actionOutput.length < 4096) root.actionOutput += root.sanitizeText(line) + "\n"
      }
    }
    stderr: SplitParser {
      onRead: function(line) {
        if (root.actionOutput.length < 4096) root.actionOutput += root.sanitizeText(line) + "\n"
      }
    }
    onExited: function(code) {
      root.noticeError = code !== 0
      var trimmed = root.actionOutput.trim()
      root.notice = trimmed !== "" ? trimmed : (code !== 0 ? strings.t("actionFailed") : strings.t("done"))
      Qt.callLater(function() { root.refresh() })
    }
  }

  Ui.BarIconButton {
    id: barButton
    anchors.fill: parent
    bar: root.bar
    text: "\u{F0032}"
    active: root.sessionRunning
    tooltipText: root.sessionRunning
      ? strings.t("tooltipRunning").arg(root.floatingEnabled ? strings.t("modeFloating") : strings.t("modeTiled"))
      : strings.t("tooltipStopped")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.page = "settings"
        if (!root.opened) root.open()
      } else {
        root.toggle()
      }
    }
  }

  Ui.KeyboardPanel {
    id: panel
    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keys
    centerOnBar: false
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(body.implicitHeight, Style.space(620))

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: root.close()

      Column {
        id: body
        width: parent.width
        spacing: Style.spacing.sm

        // Header + Tab switcher
        Row {
          width: parent.width
          spacing: Style.spacing.sm

          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            textFormat: Text.PlainText
            text: root.sessionRunning
              ? (root.ipAddress !== "" ? (strings.t("statusRunning") + " • " + root.ipAddress) : strings.t("statusRunning"))
              : strings.t("statusStopped")
            color: root.sessionRunning ? Commons.Color.accent : Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Row {
          spacing: Style.spacing.xs
          Ui.Button {
            text: strings.t("tabControl")
            selected: root.page === "control"
            bordered: true
            focusable: true
            onClicked: root.page = "control"
          }
          Ui.Button {
            text: strings.t("tabSettings")
            selected: root.page === "settings"
            bordered: true
            focusable: true
            onClicked: root.page = "settings"
          }
          Ui.Button {
            text: root.sessionRunning ? strings.t("stop") : strings.t("start")
            bordered: true
            enabled: !root.busy
            focusable: true
            onClicked: root.runAction([root.sessionRunning ? "stop" : "start"])
          }
          Ui.Button {
            text: strings.t("refresh")
            bordered: true
            enabled: !root.busy
            focusable: true
            onClicked: root.refresh()
          }
        }

        Text {
          visible: root.notice !== "" || actionProcess.running
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: actionProcess.running ? strings.t("working") : root.notice
          color: root.noticeError ? Commons.Color.urgent : Commons.Color.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        // CONTROL PAGE
        Column {
          visible: root.page === "control"
          width: parent.width
          spacing: Style.spacing.sm

          Text {
            textFormat: Text.PlainText
            text: strings.t("sectionFloating")
            color: Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          Row {
            spacing: Style.spacing.xs
            Ui.Button {
              text: strings.t("modeFloating")
              selected: root.floatingEnabled
              bordered: true
              enabled: !root.busy
              focusable: true
              onClicked: root.runAction(["window", "--floating", "on"])
            }
            Ui.Button {
              text: strings.t("modeTiled")
              selected: !root.floatingEnabled
              bordered: true
              enabled: !root.busy
              focusable: true
              onClicked: root.runAction(["window", "--floating", "off"])
            }
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("sectionPosition")
            color: Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          Flow {
            width: parent.width
            spacing: Style.spacing.xs
            Repeater {
              model: root.positionOptions
              Ui.Button {
                required property var modelData
                text: strings.t(modelData.key)
                selected: root.floatingEnabled && root.windowPos === modelData.id
                bordered: true
                enabled: !root.busy
                focusable: true
                onClicked: root.runAction(["window", "--pos", modelData.id])
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("sectionUi")
            color: Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          Flow {
            width: parent.width
            spacing: Style.spacing.xs
            Repeater {
              model: root.uiPresets
              Ui.Button {
                required property var modelData
                text: modelData.label
                selected: root.uiPreset === modelData.id
                bordered: true
                enabled: !root.busy
                focusable: true
                onClicked: root.runAction(["ui", modelData.id])
              }
            }
          }
        }

        // SETTINGS PAGE
        Column {
          visible: root.page === "settings"
          width: parent.width
          spacing: Style.spacing.sm

          Text {
            textFormat: Text.PlainText
            text: strings.t("sectionBarPosition")
            color: Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          Flow {
            width: parent.width
            spacing: Style.spacing.xs
            Repeater {
              model: root.barSectionOptions
              Ui.Button {
                required property var modelData
                text: strings.t(modelData.key)
                selected: root.barSection === modelData.id
                bordered: true
                enabled: !root.busy
                focusable: true
                onClicked: root.runAction(["bar-section", modelData.id])
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("sectionSize")
            color: Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          Row {
            spacing: Style.spacing.xs
            Repeater {
              model: root.sizeOptions
              Ui.Button {
                required property var modelData
                text: strings.t(modelData.key)
                selected: root.sizePreset === modelData.id
                bordered: true
                enabled: !root.busy
                focusable: true
                onClicked: root.runAction(["window", "--size", modelData.id])
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("sectionPosition")
            color: Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          Flow {
            width: parent.width
            spacing: Style.spacing.xs
            Repeater {
              model: root.positionOptions
              Ui.Button {
                required property var modelData
                text: strings.t(modelData.key)
                active: root.windowPos === modelData.id
                enabled: !root.busy
                focusable: true
                onClicked: root.runAction(["window", "--pos", modelData.id])
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: strings.t("settingsHint")
            color: Commons.Color.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }
}

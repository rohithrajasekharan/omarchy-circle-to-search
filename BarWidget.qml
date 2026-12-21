import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SelectionMath.js" as MathHelper

BarWidget {
  id: root
  moduleName: "rohith.circle-to-search"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/circle-to-search.json"

  property bool popupOpen: false
  property var config: MathHelper.normalizeConfig({})
  readonly property color accentInk: (0.299 * Commons.Color.accent.r + 0.587 * Commons.Color.accent.g + 0.114 * Commons.Color.accent.b) > 0.58 ? "#101315" : "#ffffff"

  function close() {
    popupOpen = false
  }

  function setConfigValue(key, value) {
    var next = MathHelper.normalizeConfig(root.config)
    next[key] = value
    next = MathHelper.normalizeConfig(next)
    root.config = next
    configFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  function launchSearch() {
    root.popupOpen = false
    if (root.bar) root.bar.run("omarchy-shell circle-to-search toggle")
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    atomicWrites: true
    onLoaded: root.config = MathHelper.normalizeConfig(MathHelper.safeJsonParse(text(), {}))
    onFileChanged: reload()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F0978}"
    tooltipText: strings.t("tooltip", "Circle to Search (Super+Shift+L) · Right-click for options")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.popupOpen = !root.popupOpen
      } else {
        root.launchSearch()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(264))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Column {
        width: parent.width
        spacing: Style.space(2)

        Text {
          textFormat: Text.PlainText
          text: strings.t("title", "Circle to Search")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Text {
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: strings.t("subtitle", "Draw around anything to search with Google Lens or copy")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      Rectangle {
        width: parent.width
        height: Style.space(34)
        radius: Style.space(8)
        color: launchMouse.containsMouse ? Qt.lighter(Commons.Color.accent, 1.08) : Commons.Color.accent

        Row {
          anchors.centerIn: parent
          spacing: Style.space(6)
          Text {
            textFormat: Text.PlainText
            text: "\u{F0978}"
            color: root.accentInk
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Text {
            textFormat: Text.PlainText
            text: strings.t("launch", "Start Circle to Search")
            color: root.accentInk
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }
        }

        MouseArea {
          id: launchMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.launchSearch()
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(5)

        Text {
          textFormat: Text.PlainText
          text: strings.t("behavior", "On mouse release")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Row {
          spacing: Style.space(6)

          Repeater {
            model: [
              { instant: false, label: strings.t("behaviorBar", "Show bar") },
              { instant: true, label: strings.t("behaviorInstant", "Search now") }
            ]
            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: root.config.instantSearch === modelData.instant
              radius: Style.space(7)
              height: Style.space(28)
              implicitWidth: modeText.implicitWidth + Style.space(16)
              color: selected
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

              Text {
                id: modeText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label
                color: parent.selected ? root.accentInk : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: parent.selected
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setConfigValue("instantSearch", modelData.instant === true)
              }
            }
          }
        }
      }

      Row {
        width: parent.width
        Text {
          textFormat: Text.PlainText
          text: strings.t("shortcut", "Shortcut") + ": "
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
        Text {
          textFormat: Text.PlainText
          text: "Super + Shift + L"
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      Text {
        width: parent.width
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: strings.t("privacy", "Visual search sends the crop directly from your browser to Google Lens.")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
  }
}

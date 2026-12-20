import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.thepeterkovacs.thermals"
  manageIpc: false

  property var anchorItem: null
  // The bar tracks the widget mounted in its slot (BarWidget.qml), not this
  // nested panel, so popout coordination and panel switching use it.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property var host: hostWidget

  function open() { root.controller.show() }
  function close() { root.controller.hide() }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  // ------------------------------------------------------------ helpers
  readonly property string family: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property color fg: root.barForeground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent

  function full(t) { return root.host ? root.host.fmtFull(t) : "--" }
  function short(t) { return root.host ? root.host.fmt(t) : "--" }
  function nearCrit(t, crit) { return !!root.host && root.host.isNearCrit(t, crit) }

  // Bar fill for a temperature: 20 °C reads as empty and the sensor's own
  // critical point (or 100 °C) as full, so idle parts don't look half-cooked.
  function tempFraction(t, crit) {
    if (t === undefined || t < 0) return 0
    var top = crit > 0 ? crit : 100
    return Math.max(0, Math.min(1, (t - 20) / Math.max(1, top - 20)))
  }

  // Detail rows bucketed by group. Delegates below index into this rather
  // than using it as a model, so a refresh updates rows in place (and their
  // bars animate) instead of rebuilding every delegate.
  readonly property var rowsByGroup: {
    var rows = root.host ? root.host.detailRows : []
    var out = { CPU: [], GPU: [], Storage: [], Memory: [], Motherboard: [], Other: [] }
    for (var i = 0; i < rows.length; i++) {
      var g = out[rows[i].group] ? rows[i].group : "Other"
      out[g].push(rows[i])
    }
    return out
  }
  function rowsOf(group) { return root.rowsByGroup[group] || [] }

  readonly property bool hasGpu: !!root.host && root.host.gpuHeadline >= 0
  readonly property bool hasCpu: !!root.host && root.host.cpuTemp >= 0
  readonly property bool noSensors: !!root.host && root.host.hasData
    && !root.hasCpu && !root.hasGpu && root.host.detailRows.length === 0

  readonly property var levelInfo: {
    var l = root.host ? root.host.level : 0
    if (l === 2) return { text: "Hot", color: root.urgent }
    if (l === 1) return { text: "Warm", color: root.accent }
    return { text: "Normal", color: root.dim }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    // Omarchy 4.5+: content is built lazily on first open and takes keyboard
    // focus through `loadedContent`. Eager children no longer receive keys
    // (Escape/Tab), because the panel's own content Loader holds the focus.
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if ((t === "r" || t === "R") && root.host) root.host.resetPeaks()
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        // ------------------------------------------------------- header
        Item {
          width: parent.width
          implicitHeight: Math.max(title.implicitHeight, pill.implicitHeight)

          PlainText {
            id: title
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "Thermals"
            font.pixelSize: Style.font.title
            font.bold: true
          }

          Rectangle {
            id: pill
            visible: !!root.host && root.host.hasData && !root.noSensors
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            // Padding around the dot + label as a whole, not just the label.
            readonly property real padX: Style.space(10)
            readonly property real padY: Style.space(4)
            implicitWidth: pillRow.implicitWidth + padX * 2
            implicitHeight: pillRow.implicitHeight + padY * 2
            width: implicitWidth
            height: implicitHeight
            radius: height / 2
            color: Util.alpha(root.levelInfo.color, 0.12)
            border.width: 1
            border.color: Util.alpha(root.levelInfo.color, 0.45)

            Row {
              id: pillRow
              anchors.centerIn: parent
              spacing: Style.space(6)
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(5); height: width; radius: width / 2
                color: root.levelInfo.color
              }
              PlainText {
                id: pillText
                text: root.levelInfo.text.toUpperCase()
                color: root.levelInfo.color
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1
              }
            }
          }
        }

        // ----------------------------------------------- empty / loading
        PlainText {
          visible: !root.host || !root.host.hasData || root.noSensors
          width: parent.width
          wrapMode: Text.WordWrap
          color: root.dim
          text: root.noSensors
            ? "No temperature sensors found. Install lm_sensors and run "
              + "`sudo sensors-detect`, then check the output of `sensors`."
            : "Reading sensors…"
        }

        // ------------------------------------------------- headline cards
        Row {
          id: cards
          visible: root.hasCpu || root.hasGpu
          width: parent.width
          spacing: Style.space(10)
          readonly property real cardHeight: Math.max(cpuCard.implicitHeight, gpuCard.implicitHeight)

          StatCard {
            id: cpuCard
            height: cards.cardHeight
            width: (parent.width - parent.spacing) / 2
            caption: "CPU"
            glyph: root.host ? root.host.cpuGlyph : ""
            temp: root.host ? root.host.cpuTemp : -1
            peak: root.host ? root.host.cpuPeak : -1
            crit: root.host ? root.host.cpuHot : 90
            hot: !!root.host && root.host.cpuTemp >= root.host.cpuHot
            name: root.host && root.host.cpuName ? root.host.cpuName : "Processor"
            sensor: "Package"
          }
          StatCard {
            id: gpuCard
            height: cards.cardHeight
            width: (parent.width - parent.spacing) / 2
            caption: "GPU"
            glyph: root.host ? root.host.gpuGlyph : ""
            temp: root.host ? root.host.gpuHeadline : -1
            peak: root.host ? root.host.gpuPeak : -1
            crit: root.host ? root.host.gpuHot : 95
            hot: !!root.host && root.host.gpuHeadline >= root.host.gpuHot
            name: root.host && root.host.gpuDisplayName ? root.host.gpuDisplayName
              : (root.hasGpu ? "Graphics" : "Not reported")
            sensor: root.host && root.host.gpuJunction >= 0 ? "Hotspot" : "Edge"
          }
        }

        // ---------------------------------------------------------- CPU
        Section {
          title: "Processor"
          shown: root.rowsOf("CPU").length > 0

          Repeater {
            model: root.rowsOf("CPU").length
            delegate: ReadingRow {
              readonly property var r: root.rowsOf("CPU")[index] || ({})
              label: r.label || ""
              valueText: root.full(r.temp)
              peakText: root.short(r.peak)
              fraction: root.tempFraction(r.temp, r.crit)
              hot: root.nearCrit(r.temp, r.crit)
            }
          }
        }

        // ---------------------------------------------------------- GPU
        Section {
          title: "Graphics"
          shown: root.hasGpu

          Repeater {
            model: [
              { label: "Hotspot", key: "gpuJunction", crit: "gpuJunctionCrit", peak: "gpu/junction" },
              { label: "Edge",    key: "gpuEdge",     crit: "gpuEdgeCrit",     peak: "gpu/edge" },
              { label: "Memory",  key: "gpuMem",      crit: "gpuMemCrit",      peak: "gpu/mem" }
            ]
            delegate: ReadingRow {
              readonly property real t: root.host ? root.host[modelData.key] : -1
              readonly property real c: root.host ? root.host[modelData.crit] : -1
              visible: t >= 0
              label: modelData.label
              valueText: root.full(t)
              fraction: root.tempFraction(t, c)
              hot: root.nearCrit(t, c)
              peakText: root.host && root.host.peaks[modelData.peak] !== undefined
                ? root.short(root.host.peaks[modelData.peak]) : ""
            }
          }

          ReadingRow {
            readonly property real watts: root.host ? root.host.gpuPower : -1
            readonly property real cap: root.host ? root.host.gpuPowerCap : -1
            visible: watts >= 0
            label: "Power"
            valueText: Math.round(watts) + " W"
            fraction: cap > 0 ? watts / cap : 0
            showBar: cap > 0
            critText: cap > 0 ? "of " + Math.round(cap) + " W" : ""
          }

          ReadingRow {
            readonly property real rpm: root.host ? root.host.gpuFan : -1
            readonly property real fanMax: root.host ? root.host.gpuFanMax : -1
            visible: rpm >= 0
            label: "Fan"
            valueText: rpm > 0 ? String(Math.round(rpm)) : "Idle"
            critText: rpm > 0 ? "rpm" : "0 rpm"
            dimValue: rpm <= 0
            fraction: fanMax > 0 ? rpm / fanMax : 0
            showBar: fanMax > 0
          }

          // Other GPUs (an iGPU beside the discrete card).
          Repeater {
            model: root.rowsOf("GPU").length
            delegate: ReadingRow {
              readonly property var r: root.rowsOf("GPU")[index] || ({})
              label: (root.host && r.chip && root.host.gpuNameFor(r.chip)) || "Secondary GPU"
              valueText: root.full(r.temp)
              peakText: root.short(r.peak)
              fraction: root.tempFraction(r.temp, r.crit)
              hot: root.nearCrit(r.temp, r.crit)
            }
          }
        }

        // -------------------------------------------- other sensor groups
        Repeater {
          model: ["Storage", "Memory", "Motherboard", "Other"]
          delegate: Section {
            id: groupSection
            readonly property string group: modelData
            title: group
            shown: root.rowsOf(group).length > 0

            Repeater {
              model: root.rowsOf(groupSection.group).length
              delegate: ReadingRow {
                readonly property var r: root.rowsOf(groupSection.group)[index] || ({})
                label: r.label || ""
                valueText: root.full(r.temp)
                peakText: root.short(r.peak)
                fraction: root.tempFraction(r.temp, r.crit)
                hot: root.nearCrit(r.temp, r.crit)
              }
            }
          }
        }

        // ------------------------------------------------------- footer
        Column {
          visible: !!root.host && root.host.hasData && !root.noSensors
          width: parent.width
          spacing: Style.space(8)

          PanelSeparator { foreground: root.fg }

          Item {
            width: parent.width
            implicitHeight: footLeft.implicitHeight

            PlainText {
              id: footLeft
              anchors.left: parent.left
              color: root.dim
              font.pixelSize: Style.font.caption
              text: root.host
                ? "Peaks since "
                  + root.host.peaksSince.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
                  + "  ·  R to reset"
                : ""
            }
            PlainText {
              anchors.right: parent.right
              color: root.dim
              font.pixelSize: Style.font.caption
              text: root.host ? "Every " + Math.round(root.host.refreshMs / 1000) + "s" : ""
            }
          }
        }
      }
    }
  }

  // ------------------------------------------------------------ components

  // Sensor output is untrusted, so every label in the panel is plain text.
  component PlainText : Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: root.family
    font.pixelSize: Style.font.body
  }

  // A titled group of rows, preceded by a hairline.
  component Section : Column {
    property string title: ""
    property bool shown: true
    visible: shown
    width: parent ? parent.width : 0
    spacing: Style.space(8)

    PanelSeparator { foreground: root.fg }
    PanelSectionHeader {
      text: parent.title
      foreground: root.fg
      fontFamily: root.family
    }
  }

  // One reading: label, a slim gauge, the value, and its session peak.
  component ReadingRow : Item {
    id: row
    property string label: ""
    property string valueText: "--"
    property string peakText: ""
    property string critText: ""
    property real fraction: 0
    property bool hot: false
    property bool dimValue: false
    property bool showBar: true

    readonly property real valueWidth: valueMetrics.advanceWidth
    readonly property real sideWidth: sideMetrics.advanceWidth

    width: parent ? parent.width : 0
    implicitHeight: visible ? labelText.implicitHeight : 0
    height: implicitHeight

    TextMetrics { id: valueMetrics; font.family: root.family; font.pixelSize: Style.font.body; text: "888°F" }
    TextMetrics { id: sideMetrics; font.family: root.family; font.pixelSize: Style.font.caption; text: "max 888°" }

    PlainText {
      id: labelText
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width * 0.36
      text: row.label
      elide: Text.ElideRight
    }

    Rectangle {
      id: track
      visible: row.showBar
      anchors.left: labelText.right
      anchors.leftMargin: Style.space(8)
      anchors.right: valueLabel.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      height: Style.space(4)
      radius: height / 2
      color: Util.alpha(root.fg, 0.1)

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        width: Math.max(height, parent.width * Math.max(0, Math.min(1, row.fraction)))
        color: row.hot ? root.urgent : root.accent
        opacity: row.hot ? 1 : 0.8
        Behavior on width {
          NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic }
        }
        Behavior on color { ColorAnimation { duration: Style.duration(160) } }
      }
    }

    PlainText {
      id: valueLabel
      anchors.right: sideLabel.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      width: row.valueWidth
      horizontalAlignment: Text.AlignRight
      text: row.valueText
      color: row.hot ? root.urgent : (row.dimValue ? root.dim : root.fg)
      font.bold: row.hot
    }

    PlainText {
      id: sideLabel
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: row.sideWidth
      horizontalAlignment: Text.AlignRight
      text: row.critText !== "" ? row.critText : (row.peakText !== "" ? "↑ " + row.peakText : "")
      color: root.dim
      font.pixelSize: Style.font.caption
    }
  }

  // Headline reading for the CPU or GPU.
  component StatCard : Rectangle {
    id: card
    property string caption: ""
    property string glyph: ""
    property string name: ""
    property string sensor: ""
    property real temp: -1
    property real peak: -1
    property real crit: 100
    property bool hot: false

    readonly property real pad: Style.space(12)

    implicitHeight: cardColumn.implicitHeight + pad * 2
    radius: Style.cornerRadius
    color: Util.alpha(hot ? root.urgent : root.fg, hot ? 0.1 : 0.045)
    border.width: 1
    border.color: Util.alpha(hot ? root.urgent : root.fg, hot ? 0.5 : 0.08)
    Behavior on color { ColorAnimation { duration: Style.duration(160) } }

    Column {
      id: cardColumn
      x: card.pad
      y: card.pad
      width: card.width - card.pad * 2
      spacing: Style.space(4)

      Item {
        width: parent.width
        implicitHeight: capText.implicitHeight
        PlainText {
          id: capText
          anchors.left: parent.left
          text: card.caption + "  ·  " + card.sensor.toUpperCase()
          color: root.dim
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 1.2
        }
        PlainText {
          anchors.right: parent.right
          anchors.verticalCenter: capText.verticalCenter
          text: card.glyph
          color: card.hot ? root.urgent : root.dim
        }
      }

      PlainText {
        text: root.full(card.temp)
        color: card.hot ? root.urgent : root.fg
        font.pixelSize: Style.font.display
        font.bold: true
      }

      PlainText {
        width: parent.width
        text: card.name
        color: root.dim
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        // Always reserve two lines so both cards line up.
        height: Math.ceil(nameMetrics.height * 2) + 2
        FontMetrics { id: nameMetrics; font.family: root.family; font.pixelSize: Style.font.bodySmall }
      }

      Item { width: 1; height: Style.space(2) }

      Rectangle {
        width: parent.width
        height: Style.space(3)
        radius: height / 2
        color: Util.alpha(root.fg, 0.1)
        Rectangle {
          height: parent.height
          radius: parent.radius
          width: Math.max(height, parent.width * root.tempFraction(card.temp, card.crit))
          color: card.hot ? root.urgent : root.accent
          opacity: card.hot ? 1 : 0.8
          Behavior on width {
            NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic }
          }
        }
      }

      PlainText {
        width: parent.width
        elide: Text.ElideRight
        text: "Session peak " + root.short(card.peak)
        color: root.dim
        font.pixelSize: Style.font.caption
      }
    }
  }
}

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.thepeterkovacs.thermals"

  // ------------------------------------------------------------- settings
  // All optional, read from this widget's entry in ~/.config/omarchy/shell.json:
  //   { "id": "io.github.thepeterkovacs.thermals",
  //     "unit": "fahrenheit", "icons": false, "interval": 5,
  //     "cpuHot": 85, "gpuHot": 90 }
  // Values are clamped so a typo can't stall the shell or flood it with
  // processes.
  readonly property bool fahrenheit: {
    var u = String(setting("unit", "celsius")).toLowerCase()
    return u === "f" || u === "fahrenheit"
  }
  readonly property bool showIcons: setting("icons", true) !== false
  readonly property int refreshMs: clampInt(setting("interval", 3), 1, 60, 3) * 1000
  readonly property int cpuHot: clampInt(setting("cpuHot", 90), 40, 120, 90)
  readonly property int gpuHot: clampInt(setting("gpuHot", 95), 40, 120, 95)
  // Optional CPU power limit in watts (e.g. 162 for a 7800X3D's PPT). The
  // kernel doesn't expose it without root, so the CPU power gauge only
  // draws when this is set.
  readonly property int cpuPowerCap: clampInt(setting("cpuPowerCap", 0), 0, 1000, 0)
  // Headline readings this far below the threshold count as "warm".
  readonly property int warmMargin: 15

  function clampInt(v, lo, hi, fallback) {
    var n = Math.round(Number(v))
    if (!isFinite(n)) return fallback
    return Math.max(lo, Math.min(hi, n))
  }

  // ------------------------------------------------------------------ state
  // All temperatures in °C. -1 means "not reported by this machine".
  //
  // CPU: the package/die temperature (Tctl on AMD, Package id 0 on Intel) is
  // the industry-standard headline number and what appears on the bar.
  // GPU: modern cards throttle on the hotspot (junction) sensor, so that is
  // the headline number; we fall back to edge when a card has no junction.
  property real cpuTemp: -1        // CPU package/die
  property real gpuHeadline: -1    // hotspot if present, else edge
  property real gpuEdge: -1
  property real gpuJunction: -1
  property real gpuMem: -1
  property real gpuEdgeCrit: -1
  property real gpuJunctionCrit: -1
  property real gpuMemCrit: -1
  property real gpuPower: -1       // W
  property real gpuPowerCap: -1    // W
  property real cpuPower: -1       // W, socket power (AMD, via the iGPU's SMU)
  property string cpuChip: ""
  property string gpuChip: ""

  // Human-readable hardware names for the panel cards, resolved once.
  property string cpuName: ""
  property string gpuName: ""

  // Detail-panel rows: { key, group, label, temp, crit, peak }.
  property var detailRows: []

  // Highest reading seen per row key (and the two headlines) this session.
  property var peaks: ({})
  property real cpuPeak: -1
  property real gpuPeak: -1
  property date peaksSince: new Date()

  // True once a `sensors` run has parsed, so the panel can tell
  // "still loading" apart from "lm_sensors reports nothing".
  property bool hasData: false

  // Hard limits so a malformed or unexpectedly large `sensors -j` output can
  // never exhaust this long-lived shell process. Typical output is a few KB,
  // so these leave ample headroom for many-sensor machines while bounding the
  // worst case. Bytes and time are capped at the OS level (see sensorsProc)
  // before the collector retains anything; maxRows/maxLabelLen bound only the
  // detail-panel model, never the CPU/GPU headline detection.
  readonly property int maxBytes: 262144    // 256 KiB producer byte cap
  readonly property int procTimeout: 5      // seconds; hard process deadline
  readonly property int maxRows: 256        // detail rows to keep
  readonly property int maxLabelLen: 64     // per-row label length

  // 0 = normal, 1 = warm, 2 = hot. Drives the bar color and the panel pill.
  readonly property int level: {
    if ((cpuTemp >= 0 && cpuTemp >= cpuHot) || (gpuHeadline >= 0 && gpuHeadline >= gpuHot))
      return 2
    for (var i = 0; i < detailRows.length; i++)
      if (isNearCrit(detailRows[i].temp, detailRows[i].crit)) return 2
    if ((cpuTemp >= 0 && cpuTemp >= cpuHot - warmMargin)
        || (gpuHeadline >= 0 && gpuHeadline >= gpuHot - warmMargin))
      return 1
    return 0
  }

  function isNearCrit(temp, crit) {
    return crit > 0 && temp >= 0 && temp >= crit - 5
  }

  // ------------------------------------------------------------ formatting
  function toUnit(c) { return fahrenheit ? c * 9 / 5 + 32 : c }

  // "47°" — the compact bar form.
  function fmt(t) {
    return t >= 0 ? Math.round(toUnit(t)) + "°" : "--"
  }

  // "47°C" / "117°F" — the panel form.
  function fmtFull(t) {
    return (t !== undefined && t >= 0)
      ? Math.round(toUnit(t)) + (fahrenheit ? "°F" : "°C") : "--"
  }

  function resetPeaks() {
    cpuPeak = cpuTemp
    gpuPeak = gpuHeadline
    peaksSince = new Date()
    // Re-seed the row peaks from the current readings.
    var rows = detailRows.slice()
    var next = ({})
    if (gpuJunction >= 0) next["gpu/junction"] = gpuJunction
    if (gpuEdge >= 0) next["gpu/edge"] = gpuEdge
    if (gpuMem >= 0) next["gpu/mem"] = gpuMem
    for (var i = 0; i < rows.length; i++) {
      rows[i] = Object.assign({}, rows[i], { peak: rows[i].temp })
      next[rows[i].key] = rows[i].temp
    }
    peaks = next
    detailRows = rows
  }

  function refresh() {
    if (!sensorsProc.running) sensorsProc.running = true
  }

  // ---------------------------------------------------------- panel wiring
  readonly property bool opened: panelLoader.item
    ? panelLoader.item.opened === true
    : false
  readonly property bool popoutSwitchClosing: panelLoader.item
    ? panelLoader.item.popoutSwitchClosing === true
    : false

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    if (!panelLoader.item) return
    panelLoader.item.bar = root.bar
    panelLoader.item.anchorItem = button
    panelLoader.item.hostWidget = root
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Widen the open-panel underline to span both temperature values, rather
  // than the bar's default 55%-of-slot mark which is too short for our label.
  readonly property real openPanelIndicatorWidth:
    (button.labelWidth > 0 ? button.labelWidth : button.implicitWidth) + Style.space(4)

  onBarChanged: injectPanel()

  // --------------------------------------------------------------- parsing
  //
  // Vendor-agnostic parse of `sensors -j`. Rather than hard-coding one chip
  // name per vendor, we classify each chip by well-known driver prefixes and
  // fall back to sensible heuristics, so AMD, Intel, and common add-in
  // sensors all light up without per-machine tweaks.

  function firstInput(obj) {
    if (!obj || typeof obj !== "object") return -1
    for (var k in obj)
      if (k.indexOf("temp") === 0 && k.indexOf("_input") >= 0 && typeof obj[k] === "number")
        return obj[k]
    return -1
  }

  // First numeric field matching `prefix*suffix` (e.g. "fan", "_input").
  function fieldOf(obj, prefix, suffix) {
    if (!obj || typeof obj !== "object") return -1
    for (var k in obj)
      if (k.indexOf(prefix) === 0 && k.indexOf(suffix) > 0 && typeof obj[k] === "number")
        return obj[k]
    return -1
  }

  // Pull a *_crit reading out of a channel object, if present and sane.
  function critOf(obj) {
    if (!obj || typeof obj !== "object") return -1
    for (var k in obj)
      if (k.indexOf("_crit") >= 0 && k.indexOf("_crit_") < 0
          && typeof obj[k] === "number" && obj[k] > 0 && obj[k] < 200)
        return obj[k]
    return -1
  }

  function isCpuChip(chip) {
    // AMD: k10temp / zenpower ; Intel: coretemp / (some) k8temp
    return chip.indexOf("k10temp") === 0
        || chip.indexOf("zenpower") === 0
        || chip.indexOf("coretemp") === 0
        || chip.indexOf("k8temp") === 0
  }

  function isGpuChip(chip) {
    // AMD discrete/APU: amdgpu ; Intel: i915 / xe / intel
    return chip.indexOf("amdgpu") === 0
        || chip.indexOf("i915") === 0
        || chip.indexOf("xe-") === 0
        || chip.indexOf("intel") === 0 && chip.indexOf("gpu") >= 0
  }

  function isNetworkChip(chip) {
    return chip.indexOf("mt79") === 0 || chip.indexOf("iwlwifi") === 0
        || chip.indexOf("r8169") === 0 || chip.indexOf("ath1") === 0
        || chip.indexOf("igc") === 0 || chip.indexOf("e1000") === 0
  }

  // Clamp a label to a sane length so a pathological chip/channel name can't
  // bloat the model or the panel layout.
  function clampLabel(s) {
    s = String(s)
    return s.length > root.maxLabelLen ? s.substring(0, root.maxLabelLen) : s
  }

  // "Tccd1" -> "CCD 1", "Core 0" stays, generic "temp1" -> "".
  function cpuLabel(ch) {
    var m = /^Tccd(\d+)$/.exec(ch)
    if (m) return "CCD " + m[1]
    return ch
  }

  // Trim the "-pci-00c3" bus suffix off a chip name for tidy labels.
  function shortChip(chip) {
    var i = chip.indexOf("-")
    return i > 0 ? chip.substring(0, i) : chip
  }

  // Record `t` into `next`, carrying the previous peak from `prev`. `next`
  // is rebuilt every run, so keys for sensors that vanish don't accumulate.
  function trackPeak(prev, next, key, t) {
    var p = prev[key]
    var v = (p === undefined || t > p) ? t : p
    next[key] = v
    return v
  }

  function parseSensors(jsonText) {
    // `jsonText` is already bounded to `maxBytes` by the OS-level `head -c`
    // in sensorsProc, so JSON.parse can never see an unbounded string.
    var data
    try {
      data = JSON.parse(jsonText)
    } catch (e) {
      // Keep the last-good readings rather than blanking the bar. This is the
      // fail-safe path for a truncated/garbled producer; with ~100x headroom
      // over typical output it should only ever fire under abuse.
      return
    }
    if (!data || typeof data !== "object") return

    var cpu = -1, cpuChipName = ""
    var gpu = null, gpuScore = -1
    var gpus = []
    var rows = []
    var prevPeaks = root.peaks
    var peaks = ({})

    // Sort chip names so per-kind numbering ("NVMe 1", "DIMM 2") is stable
    // run to run regardless of `sensors` key order. The chip count is already
    // bounded by `maxBytes`, so every chip is scanned for the headlines; only
    // `rows` (the detail-panel model) is item-capped.
    var chips = Object.keys(data).sort()
    var counters = {}

    function push(key, group, label, obj) {
      if (rows.length >= root.maxRows) return
      var t = firstInput(obj)
      if (t < 0) return
      rows.push({ key: key, group: group, label: clampLabel(label), temp: t,
                  crit: critOf(obj), peak: trackPeak(prevPeaks, peaks, key, t) })
    }

    for (var ci = 0; ci < chips.length; ci++) {
      var chip = chips[ci]
      var block = data[chip]
      if (!block || typeof block !== "object") continue

      // ---------------------------------------------------------- CPU
      if (isCpuChip(chip)) {
        // Preferred package channels first, then any channel as a fallback.
        var pkg = -1
        if (block["Tctl"] !== undefined) pkg = firstInput(block["Tctl"])
        else if (block["Package id 0"] !== undefined) pkg = firstInput(block["Package id 0"])
        else if (block["Tdie"] !== undefined) pkg = firstInput(block["Tdie"])
        if (pkg < 0) {
          for (var ck in block) {
            var cv = firstInput(block[ck])
            if (cv >= 0) { pkg = cv; break }
          }
        }
        if (pkg >= 0 && (cpu < 0 || pkg > cpu)) { cpu = pkg; cpuChipName = chip }

        // Per-core / CCD detail rows (the package channel is the headline).
        for (var cc in block) {
          if (cc === "Adapter" || cc === "Tctl" || cc === "Tdie" || cc === "Package id 0") continue
          push(chip + "/" + cc, "CPU", cpuLabel(cc), block[cc])
        }
      }

      // ---------------------------------------------------------- GPU
      else if (isGpuChip(chip)) {
        var info = {
          chip: chip,
          edge: block["edge"] !== undefined ? firstInput(block["edge"]) : -1,
          junc: block["junction"] !== undefined ? firstInput(block["junction"]) : -1,
          mem: block["mem"] !== undefined ? firstInput(block["mem"]) : -1,
          edgeCrit: critOf(block["edge"]),
          juncCrit: critOf(block["junction"]),
          memCrit: critOf(block["mem"]),
          power: -1, powerCap: -1
        }
        // Intel GPUs typically expose a single "temp1" channel.
        if (info.edge < 0 && info.junc < 0) {
          for (var gk in block) {
            var gv = firstInput(block[gk])
            if (gv >= 0) { info.edge = gv; info.edgeCrit = critOf(block[gk]); break }
          }
        }
        for (var pk in block) {
          var ch = block[pk]
          if (!ch || typeof ch !== "object") continue
          if (info.power < 0) {
            var pw = fieldOf(ch, "power", "_average")
            if (pw < 0) pw = fieldOf(ch, "power", "_input")
            if (pw >= 0) { info.power = pw; info.powerCap = fieldOf(ch, "power", "_cap") }
          }
        }
        if (info.edge < 0 && info.junc < 0) continue

        // Prefer the GPU with the richest sensors (the discrete card over an
        // integrated one): junction and memory channels are discrete-only.
        var score = (info.junc >= 0 ? 2 : 0) + (info.mem >= 0 ? 1 : 0)
        gpus.push(info)
        if (score > gpuScore) { gpu = info; gpuScore = score }
      }

      // ------------------------------------------------ everything else
      // NVMe drives, motherboard and RAM — surface them in the panel under a
      // friendly group. Network adapters and anything unrecognised (USB
      // controllers and the like) are dropped; they add noise, not signal.
      else if (!isNetworkChip(chip)) {
        var kind = shortChip(chip)
        var group = "Other", name = kind
        if (kind === "nvme") { group = "Storage"; name = "NVMe" }
        else if (kind === "drivetemp") { group = "Storage"; name = "Drive" }
        else if (kind === "spd5118" || kind === "jc42") { group = "Memory"; name = "DIMM" }
        else if (kind.indexOf("nct") === 0 || kind.indexOf("it87") === 0) group = "Motherboard"

        if (group === "Other") continue
        if (group === "Storage" || group === "Memory") {
          // One row per device: its composite/first channel. Drives also
          // report per-die "Sensor N" channels, which are noise at a glance.
          counters[name] = (counters[name] || 0) + 1
          var label = name + " " + counters[name]
          var main = block["Composite"] !== undefined ? "Composite" : ""
          if (!main) {
            for (var mk in block) if (firstInput(block[mk]) >= 0) { main = mk; break }
          }
          if (main) push(chip + "/" + main, group, label, block[main])
        } else {
          for (var ok in block) {
            if (ok === "Adapter") continue
            push(chip + "/" + ok, group, ok, block[ok])
          }
        }
      }
    }

    // CPU power. On AMD the integrated GPU's "PPT" channel is the SMU's
    // socket power for the whole package, readable without root (RAPL's
    // energy counters are root-only). Secondary GPUs aren't listed otherwise.
    var cpuPw = -1
    if (cpuChipName.indexOf("k10temp") === 0 || cpuChipName.indexOf("zenpower") === 0) {
      for (var gi = 0; gi < gpus.length; gi++) {
        var g = gpus[gi]
        if (g !== gpu && g.chip.indexOf("amdgpu") === 0 && g.junc < 0 && g.power >= 0) {
          cpuPw = g.power; break
        }
      }
    }

    // Session peaks for the primary GPU's own channels.
    if (gpu) {
      if (gpu.junc >= 0) trackPeak(prevPeaks, peaks, "gpu/junction", gpu.junc)
      if (gpu.edge >= 0) trackPeak(prevPeaks, peaks, "gpu/edge", gpu.edge)
      if (gpu.mem >= 0) trackPeak(prevPeaks, peaks, "gpu/mem", gpu.mem)
    }

    root.cpuTemp = cpu
    root.cpuChip = cpuChipName
    root.gpuEdge = gpu ? gpu.edge : -1
    root.gpuJunction = gpu ? gpu.junc : -1
    root.gpuMem = gpu ? gpu.mem : -1
    root.gpuEdgeCrit = gpu ? gpu.edgeCrit : -1
    root.gpuJunctionCrit = gpu ? gpu.juncCrit : -1
    root.gpuMemCrit = gpu ? gpu.memCrit : -1
    root.gpuPower = gpu ? gpu.power : -1
    root.gpuPowerCap = gpu ? gpu.powerCap : -1
    root.cpuPower = cpuPw
    root.gpuHeadline = gpu ? (gpu.junc >= 0 ? gpu.junc : gpu.edge) : -1
    root.gpuChip = gpu ? gpu.chip : ""
    if (cpu >= 0) root.cpuPeak = Math.max(root.cpuPeak, cpu)
    if (root.gpuHeadline >= 0) root.gpuPeak = Math.max(root.gpuPeak, root.gpuHeadline)
    root.peaks = peaks
    root.detailRows = rows
    root.hasData = true

    // Resolve the card's marketing name once its PCI address is known.
    if (gpu) root.requestGpuName(gpu.chip)
  }

  // --------------------------------------------------------- hardware names

  // "AMD Ryzen 7 7800X3D 8-Core Processor" -> "AMD Ryzen 7 7800X3D".
  function tidyCpuName(s) {
    s = String(s || "").replace(/\((R|TM|tm|r)\)/g, "")
    s = s.replace(/\s+\d+-Core Processor\s*$/i, "")
    s = s.replace(/\s+(CPU|Processor)\b.*$/i, "")
    s = s.replace(/\s+with Radeon.*$/i, "")
    s = s.replace(/^\s*(AMD|Intel)\s+/i, "")
    s = s.replace(/^Core\s+(i\d)/i, "Core $1")
    return clampLabel(s.replace(/\s+/g, " ").trim())
  }

  // Just the model: "NITRO+ RX 7900 XTX Vapor-X" -> "RX 7900 XTX",
  // "GeForce RTX 4080 SUPER" -> "RTX 4080 SUPER". "" if none is found.
  function gpuModel(s) {
    var m = /\b(RX|RTX|GTX|Arc|Radeon)\s+[A-Z]{0,2}\d{3,4}[A-Z]{0,2}(\s+(XTX|XT|GRE|Ti|SUPER|Super|M))*\b/.exec(String(s || ""))
    return m ? m[0] : ""
  }

  // `lspci -mm` line -> "RX 7900 XTX" / "Radeon 610M".
  // Prefers an unambiguous bracketed product name, then the board's own
  // subsystem name, then the raw device string; each trimmed to the model.
  function tidyGpuName(line) {
    var n = tidyGpuNameFull(line)
    return gpuModel(n) || n
  }

  function tidyGpuNameFull(line) {
    var fields = []
    var re = /"([^"]*)"/g, m
    while ((m = re.exec(String(line || ""))) !== null) fields.push(m[1])
    if (fields.length < 3) return ""
    var device = fields[2]
    var sub = fields.length >= 5 ? fields[4] : ""
    var bracket = /\[([^\]]+)\]\s*$/.exec(device)
    if (bracket && bracket[1].indexOf("/") < 0) return clampLabel(bracket[1])
    if (sub && !/^Device [0-9a-f]{4}$/i.test(sub)) return clampLabel(sub)
    return clampLabel(bracket ? bracket[1] : device)
  }

  // chip -> resolved name; "" while pending. Plain object, mutated by copy.
  property var gpuNames: ({})
  property var gpuNameQueue: []

  // "amdgpu-pci-0300" -> "03:00.0". Strictly hex-validated, since the
  // result is handed to lspci as an argument.
  function pciAddress(chip) {
    var m = /-pci-([0-9a-f]{2})([0-9a-f]{2})$/.exec(chip)
    if (!m) return ""
    var devfn = parseInt(m[2], 16)
    return m[1] + ":" + ("0" + (devfn >> 3).toString(16)).slice(-2) + "." + (devfn & 7)
  }

  function requestGpuName(chip) {
    if (gpuNames[chip] !== undefined || gpuNameQueue.indexOf(chip) >= 0) return
    if (!pciAddress(chip)) {
      var n = Object.assign({}, gpuNames); n[chip] = ""; gpuNames = n
      return
    }
    gpuNameQueue = gpuNameQueue.concat([chip])
    Qt.callLater(nextGpuName)
  }

  function nextGpuName() {
    if (gpuNameProc.running || gpuNameQueue.length === 0) return
    gpuNameProc.chip = gpuNameQueue[0]
    gpuNameProc.command = ["lspci", "-mm", "-s", pciAddress(gpuNameProc.chip)]
    gpuNameProc.running = true
  }

  function gpuNameFor(chip) {
    var n = gpuNames[chip]
    return n ? n : ""
  }

  Process {
    id: gpuNameProc
    property string chip: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var n = Object.assign({}, root.gpuNames)
        n[gpuNameProc.chip] = root.tidyGpuName(String(text).substring(0, 1024))
        root.gpuNames = n
      }
    }
    onExited: {
      if (root.gpuNames[chip] === undefined) {
        var n = Object.assign({}, root.gpuNames); n[chip] = ""; root.gpuNames = n
      }
      root.gpuNameQueue = root.gpuNameQueue.filter(function(c) { return c !== gpuNameProc.chip })
      Qt.callLater(root.nextGpuName)
    }
  }

  readonly property string gpuDisplayName: gpuNameFor(gpuChip)

  Process {
    id: cpuNameProc
    running: true
    command: ["sh", "-c", "grep -m1 -E '^(model name|Model|Hardware)' /proc/cpuinfo | cut -d: -f2- | head -c 256"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.cpuName = root.tidyCpuName(text)
    }
  }

  // ------------------------------------------------------------- sampling

  Process {
    id: sensorsProc
    // Bound the producer at the OS level *before* QML collects anything:
    //   timeout -k 1 N ...  — hard deadline; kills a hung `sensors` process
    //   head -c BYTES       — caps stdout bytes (SIGPIPEs sensors once full)
    // so the StdioCollector below can never retain more than `maxBytes`.
    command: ["sh", "-c",
      "timeout -k 1 " + root.procTimeout
        + " sensors -j 2>/dev/null | head -c " + root.maxBytes]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseSensors(text)
    }
  }

  Timer {
    interval: root.refreshMs
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  // ------------------------------------------------------------------ bar

  // Nerd Font glyphs: nf-oct-cpu and nf-md-expansion_card.
  readonly property string cpuGlyph: String.fromCodePoint(0xF4BC)
  readonly property string gpuGlyph: String.fromCodePoint(0xF08AE)

  readonly property string barText: {
    var cpu = fmt(cpuTemp), gpu = fmt(gpuHeadline)
    if (vertical) return cpu + "\n" + gpu
    if (!showIcons) return cpu + " " + gpu
    return cpuGlyph + " " + cpu + " " + gpuGlyph + " " + gpu
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barText
    active: root.level === 2
    tooltipText: root.opened ? ""
      : "CPU package " + root.fmtFull(root.cpuTemp) + "  ·  GPU hotspot " + root.fmtFull(root.gpuHeadline)
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
      else if (buttonCode === Qt.MiddleButton) root.refresh()
    }
  }
}

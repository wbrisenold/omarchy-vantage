import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Vorssaint menu panel, matched to the upstream SwiftUI panel (MenuPanelView):
// 332px card with 12px padding, centered brand mark, solid-blue icon tabs, one
// section at a time, 10px uppercase section labels, per-item cards, macOS-style
// switches, and a Settings / Quit footer.
Panel {
  id: root
  moduleName: "ken.vantage"
  ipcTarget: "ken.vantage"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property string corePath: Quickshell.env("HOME") + "/.config/omarchy/plugins/ken.vantage/vantage.py"

  property var stateData: ({})
  property var catalog: []
  property var metrics: ({})
  readonly property string barMetric: root.hostWidget && root.hostWidget.barMetric ? root.hostWidget.barMetric : "disk-free"
  property var moduleData: ({})
  property int activeTab: 0
  property string activeModule: ""
  property int selectedIndex: 0
  // Keyboard cursor stays hidden until an arrow key is used, so the panel does
  // not open with a row already highlighted.
  property bool keyboardCursor: false
  property string query: ""
  property var cpuHistory: []
  property var memHistory: []
  property string warningNotice: ""
  property var warningRules: ({})
  property string thresholdKind: ""
  property string filterText: ""
  property string pendingRemove: ""
  property string moduleNotice: ""
  property string pendingScreen: ""
  property string screenInputMode: ""
  property string screenInput: ""
  property int screenYearOffset: 0
  readonly property var editedWarning: root.warningRules[root.thresholdKind] || null
  property var collapsedGroups: ({})
  // Which page the in-flight data request belongs to. One Process serves every
  // page, so a slow answer (the Settings upstream check) must not land on a
  // page the user already moved to.
  property string dataRequest: ""
  // Encrypted DNS and MAC/IP identity: the two privacy controls in the Network
  // tab. The scripts do the writing (root via pkexec); this panel only reads
  // their state and shows what the last change really did.
  readonly property string dnsScript: String(Qt.resolvedUrl("bin/dot-dns")).replace(/^file:\/\//, "")
  readonly property string identityScript: String(Qt.resolvedUrl("bin/net-identity")).replace(/^file:\/\//, "")
  property bool dnsBusy: false
  property string networkNotice: ""
  property string identityNotice: ""
  // Wi-Fi control: the radio, the link, the nearby list and, when a network
  // needs one, a passphrase typed into a field (sent over stdin, not argv).
  property string wifiNotice: ""
  property string wifiPrompt: ""
  property var wifiStatus: null
  property var wifiNetworks: []
  property var networkDetails: ({})
  property double lastWifiScan: 0
  property bool wifiScanPending: false
  readonly property bool networkVisible: root.opened && root.activeTab === 1 && root.activeModule === ""

  // ---------------------------------------------------------------- tokens
  // Omarchy theme palette: the active theme accent drives highlights, text and
  // hairlines come from the popup surface, and labels use the shell font.
  readonly property color blue: Commons.Color.accent
  readonly property color ink: Commons.Color.popups.text
  readonly property color dim: Qt.rgba(ink.r, ink.g, ink.b, 0.58)
  readonly property color faint: Qt.rgba(ink.r, ink.g, ink.b, 0.34)
  readonly property color cardFill: Style.normalFill
  readonly property color cardBorder: Qt.rgba(ink.r, ink.g, ink.b, 0.16)
  readonly property color rowHot: Style.hoverFill
  readonly property color tileFill: Style.normalFill
  readonly property string uiFont: Style.font.family
  readonly property int cardRadius: Style.cornerRadius

  readonly property var tabs: [
    { id: "system", label: "System", glyph: "󰓅" },
    { id: "network", label: "Network", glyph: "󰖟" },
    { id: "processes", label: "Processes", glyph: "󰆍" },
    { id: "audio", label: "Audio", glyph: "󰕾" },
    { id: "display", label: "Display", glyph: "󰍹" },
    { id: "controls", label: "Controls", glyph: "󰒓" },
    { id: "utilities", label: "Utilities", glyph: "󰉉" }
  ]

  readonly property var controlGroups: [
    { title: "WINDOWS", ids: ["switcher", "dock", "window-layout", "apps"] },
    { title: "FILES", ids: ["shelf", "clipboard"] },
    { title: "TOOLS", ids: ["quick-toggles", "command-bar", "snippets", "cleanup", "ports", "input"] }
  ]
  readonly property var utilityIds: ["clipboard", "shelf", "command-bar", "pods", "fan", "gpu-boot", "snippets", "cleanup", "ports", "apps", "startup", "plugins", "screentime", "input", "settings"]

  function moduleState(id) { return (root.stateData && root.stateData.modules && root.stateData.modules[id]) || ({}) }
  function moduleEnabled(id) { var m = root.moduleState(id); return m.installed !== false && m.enabled !== false }
  function moduleName(id) {
    for (var i = 0; i < root.catalog.length; i++) if (root.catalog[i].id === id) return root.catalog[i].name
    return id
  }
  function moduleCaption(id) {
    for (var i = 0; i < root.catalog.length; i++) if (root.catalog[i].id === id) return root.catalog[i].description
    return ""
  }
  function glyphFor(id) {
    var map = {
      "switcher": "󰓅", "dock": "󰍹", "window-layout": "󰖲", "shelf": "󰉉",
      "quick-toggles": "󰒓", "clipboard": "󰅇", "command-bar": "󰆍",
      "pods": "󰏖", "fan": "󰈐", "gpu-boot": "󰢮", "settings": "󰒓",
      "snippets": "󰅇", "cleanup": "󰃢", "ports": "󰈀", "apps": "󰅖", "input": "󰍽",
      "startup": "󰀹", "plugins": "󰐱",
      "screentime": "󰥔",
      "monitor": "󰓅", "processes": "󰆍", "audio": "󰕾", "display": "󰍹"
    }
    return map[id] || "󰒓"
  }
  function fmtBytes(value) {
    var n = Number(value) || 0
    var units = ["B", "KB", "MB", "GB", "TB"]
    var i = 0
    while (n >= 1024 && i < units.length - 1) { n /= 1024; i++ }
    return (i === 0 ? Math.round(n) : n.toFixed(n >= 10 ? 1 : 2)) + " " + units[i]
  }
  function pct(value) { return value === null || value === undefined ? "—" : Math.round(Number(value)) + "%" }
  function batteryPresent() {
    return !!(root.metrics && root.metrics.battery && root.metrics.battery.present === true)
  }
  function batteryPower() {
    var b = (root.metrics && root.metrics.battery) || ({})
    if (b.power === null || b.power === undefined) return String(b.status || "—")
    return Number(b.power).toFixed(1) + " W"
  }
  function gpuPercent() {
    var gpu = (root.metrics && root.metrics.gpu) || ({})
    if (gpu.usage === null || gpu.usage === undefined) return null
    return Number(gpu.usage)
  }
  function uptimeText(seconds) {
    var s = Number(seconds) || 0
    var d = Math.floor(s / 86400), h = Math.floor((s % 86400) / 3600), m = Math.floor((s % 3600) / 60)
    if (d > 0) return "Up for " + d + "d " + h + "h"
    if (h > 0) return "Up for " + h + "h " + m + "min"
    return "Up for " + m + "min"
  }

  // ---------------------------------------------------------------- rows
  function warningRows() {
    return (root.metrics.alerts || []).map(alert => ({
      kind: "warning", glyph: "󰀦", title: String(alert.message),
      caption: "Edit threshold", chevron: true, act: "warning-settings", arg: alert.kind
    }))
  }
  function rowsFor(tab) {
    if (tab === 0) return root.warningRows()
    if (tab === 1) return networkRows()
    if (tab === 2) return processRows()
    if (tab === 3) return audioRows()
    if (tab === 4) return displayRows()
    if (tab === 5) return controlRows()
    if (tab === 6) return utilityRows()
    return []
  }
  function rows() {
    if (root.activeModule !== "") return root.detailRows()
    return root.rowsFor(root.activeTab)
  }
  function rowCount() {
    if (root.activeTab === 5) {
      var n = 0
      for (var i = 0; i < root.controlGroups.length; i++) n += root.controlGroups[i].ids.length
      return n
    }
    return root.rows().length
  }

  function networkRows() {
    var m = root.networkDetails
    var n = root.metrics.network || m.traffic || ({})
    var wifi = root.wifiStatus || ({})
    var on = wifi.radio === "on"
    var rows = [{ kind: "header", title: "Wi-Fi" }]
    var notice = wifiProc.joinTarget ? "Connecting to " + wifiProc.joinTarget + "…" : root.wifiNotice
    if (notice) rows.push({ glyph: "󰅚", title: notice, kind: "value" })
    if (root.wifiStatus === null) {
      // No radio state yet: show the wait, not a switch in the off position.
      rows.push({ glyph: "󰖩", title: "Wi-Fi", caption: "Reading network state…", kind: "value" })
    } else if (!wifi.radio) {
      rows.push({ glyph: "󰅚", title: "Wi-Fi controls unavailable", caption: "The network CLI did not answer", kind: "value" })
    } else {
      rows.push({
        glyph: on ? "󰖩" : "󰖪", title: "Wi-Fi",
        caption: on ? "On" + (wifi.device ? " · " + wifi.device : "") : "Off · turn on to see networks",
        kind: "toggle", checked: on, act: "wifi-radio"
      })
      if (on) {
        if (wifi.connected) {
          rows.push({
            glyph: "󰖩", title: String(wifi.ssid || "Connected"),
            caption: ["Connected", wifi.security || "", wifi.signal ? wifi.signal + "%" : "",
              wifi.band ? wifi.band + " GHz" : ""].filter(Boolean).join(" · "),
            value: String(wifi.ip || ""), kind: "value"
          })
        } else {
          rows.push({ glyph: "󰖪", title: "Not connected", caption: "Choose a network below", kind: "value" })
        }
        rows.push({ glyph: "󰑓", title: "Scan for networks",
          caption: wifiNetworksProc.scanning ? "Looking for networks…"
            : root.wifiScanPending ? "Scan queued…"
            : wifiNetworksProc.scanFailed ? "Scan failed · try again" : "Refresh the list",
          kind: "action", act: "wifi-scan" })
        var nets = root.wifiNetworks
        var statusMatchesList = nets.some(net => net.ssid === wifi.ssid)
        for (var w = 0; w < nets.length; w++) {
          var net = nets[w]
          var connected = wifi.connected && (statusMatchesList ? net.ssid === wifi.ssid : net.connected)
          var bands = Array.isArray(net.bands) ? net.bands.join("/") : ""
          rows.push({
            glyph: "󰖩", title: String(net.ssid || "network"),
            caption: [net.security === "open" ? "Open" : net.security,
              net.signal + "%", bands ? bands + " GHz" : ""].filter(Boolean).join(" · "),
            kind: connected ? "value" : "select",
            checked: connected,
            act: connected ? "" : "wifi-connect", arg: net.ssid
          })
        }
        if (nets.length === 0 && !wifiNetworksProc.running)
          rows.push({ glyph: "󰖪", title: "No networks found", caption: "Scan to look again", kind: "value" })
        rows.push({ glyph: "󰒓", title: "Band", caption: "Wi-Fi frequency", value: root.wifiBandLabel(wifi.band_selected), kind: "action", act: "wifi-band" })
        if (wifi.gateway)
          rows.push({ glyph: "󰈀", title: "Router", caption: "Open the router page", value: String(wifi.gateway), kind: "action", act: "open-router", chevron: true })
        if (wifi.connected)
          rows.push({ glyph: "󰅖", title: "Disconnect", caption: "Leave " + String(wifi.ssid || "this network"), kind: "button", actionText: "Disconnect", act: "wifi-disconnect" })
      }
    }
    rows.push({ kind: "header", title: "Traffic" })
    rows.push({ glyph: "󰇚", title: "Received", value: root.fmtBytes(n.rx), kind: "value" })
    rows.push({ glyph: "󰕒", title: "Sent", value: root.fmtBytes(n.tx), kind: "value" })
    rows.push({ kind: "header", title: "Speed test" })
    rows.push({ glyph: "󰓅", title: "Run speed test", caption: "10 MB download", kind: "action", act: "speedtest" })
    if (m.speedtest && m.speedtest.mbps)
      rows.push({ glyph: "󰓅", title: "Last: " + Number(m.speedtest.mbps).toFixed(1) + " Mbps", caption: "Measured download speed", kind: "value" })
    rows.push({ kind: "header", title: "DNS · Encrypted (DoT)" })
    // Keep the result next to the control that produced it, not at the list
    // bottom where it needs a scroll to be seen.
    if (root.dnsBusy) rows.push({ glyph: "󰑓", title: "Applying DNS…", kind: "value" })
    else if (root.networkNotice !== "") rows.push({ glyph: "󰅚", title: root.networkNotice, kind: "value" })
    if (m.dnsError) rows.push({ glyph: "󰅚", title: String(m.dnsError), kind: "value" })
    else {
      rows.push({ glyph: "󰖟", title: "Automatic", caption: "The router's DNS · clears encrypted DNS",
        kind: "select", checked: m.dnsState === "off", act: "dns", arg: "off" })
      if (m.dnsState === "custom")
        rows.push({ glyph: "󰛳", title: "Custom encrypted DNS", caption: "Set outside this panel", kind: "value", checked: true })
    }
    var dns = Array.isArray(m.dns) ? m.dns : []
    for (var i = 0; i < dns.length; i++) {
      var p = dns[i]
      rows.push({
        glyph: "󰛳", title: String(p.label || p.id), caption: String(p.note || ""),
        kind: "select", checked: p.active === true, act: "dns", arg: String(p.id)
      })
    }
    var identity = m.identity || ({})
    rows.push({ kind: "header", title: "Identity · MAC and IP" })
    if (root.identityNotice !== "") rows.push({ glyph: "󰄬", title: root.identityNotice, kind: "value" })
    rows.push({
      glyph: "󰈀", title: "MAC address",
      caption: identity.iface ? "Interface " + identity.iface : "No active connection",
      value: identity.mac || "—", kind: "value"
    })
    rows.push({ glyph: "󰩠", title: "IP address", caption: "DHCP lease", value: identity.ip || "—", kind: "value" })
    var modes = [
      { id: "permanent", label: "Permanent", caption: "Hardware address · normal identity" },
      { id: "stable", label: "Stable", caption: "One fixed address per network" },
      { id: "random", label: "Random", caption: "A new random address on each connect" }
    ]
    for (var j = 0; j < modes.length; j++) {
      rows.push({
        glyph: "󰒓", title: modes[j].label, caption: modes[j].caption,
        kind: "select", checked: identity.mode === modes[j].id, act: "identity", arg: modes[j].id
      })
    }
    rows.push({ glyph: "󰑓", title: "Rotate now", caption: "New random MAC and a new DHCP lease", kind: "action", act: "identity", arg: "rotate", chevron: true })
    return rows
  }

  // The scripts re-exec through sudo/pkexec themselves, so they need a shell.
  function shellQuote(value) {
    return "'" + String(value).replace(/'/g, "'\\''") + "'"
  }
  function applyDns(id) {
    if (!id || dnsProc.running) return
    root.dnsBusy = true
    root.networkNotice = ""
    dnsProc.command = ["bash", "-c", root.shellQuote(root.dnsScript) + " " + root.shellQuote(id)]
    dnsProc.running = true
  }
  function applyIdentity(mode) {
    if (!mode || identityProc.running) return
    root.identityNotice = mode === "rotate" ? "Rotating the address…" : "Updating the MAC policy…"
    identityProc.command = ["bash", "-c", root.shellQuote(root.identityScript) + " " + root.shellQuote(mode)]
    identityProc.running = true
  }
  // Rotate prints what the interface really got, so the panel reports the
  // address change instead of assuming it happened.
  function wifiBandLabel(band) {
    if (!band || band === "auto") return "Automatic"
    return String(band) + " GHz"
  }
  function askWifi(ssid) {
    if (wifiProc.running) return
    var target = root.wifiNetworks.find(net => net.ssid === ssid)
    if (!target) return
    var security = target.security.toLowerCase()
    if (target.known || security === "open" || security === "owe") root.connectWifi(ssid, "")
    else root.wifiPrompt = ssid
  }
  function connectWifi(ssid, secret) {
    var dev = (root.wifiStatus || {}).device || ""
    var args = ["connect"]
    if (dev !== "") args.push("--interface", dev)
    if (secret !== "") args.push("--password-stdin")
    args.push("--", ssid)
    root.runWifi(args, secret)
  }
  function runWifi(args, secret) {
    if (wifiProc.running) return
    // An earlier status read can finish after the action has changed the link.
    wifiStatusProc.discard = wifiStatusProc.running
    root.wifiNotice = ""
    wifiProc.secret = secret || ""
    wifiProc.command = ["omarchy-network-wifi", "--json"].concat(args)
    wifiProc.running = true
  }
  function cycleWifiBand() {
    var wifi = root.wifiStatus || ({})
    var order = ["auto"]
    if (Array.isArray(wifi.band_available)) order = order.concat(wifi.band_available)
    var current = wifi.band_selected || "auto"
    var next = order[(Math.max(0, order.indexOf(current)) + 1) % order.length]
    root.runWifi(["band", next])
  }
  function refreshWifiStatus() {
    if (!root.networkVisible || wifiStatusProc.running || wifiProc.running) return
    wifiStatusProc.discard = false
    wifiStatusProc.running = true
  }
  function readWifiNetworks(scan) {
    if (!root.networkVisible || wifiNetworksProc.scanning) return
    if (scan) root.wifiScanPending = true
    var wifi = root.wifiStatus || ({})
    if (wifi.radio !== "on" || !wifi.device || wifiProc.running || wifiNetworksProc.running) return
    scan = root.wifiScanPending
    if (scan) {
      root.wifiScanPending = false
      root.lastWifiScan = Date.now()
      wifiNetworksProc.scanFailed = false
    }
    wifiNetworksProc.command = ["timeout", scan ? "15s" : "5s", "omarchy-network-wifi", "--json",
      scan ? "scan" : "list", "--interface", wifi.device]
    wifiNetworksProc.running = true
  }
  function applyWifiStatus(status) {
    var previous = root.wifiStatus || ({})
    if (JSON.stringify(status) !== JSON.stringify(previous)) root.wifiStatus = status
    if (previous.radio !== status.radio || previous.device !== status.device) {
      root.wifiNetworks = []
      root.lastWifiScan = 0
      root.readWifiNetworks(false)
    }
  }
  function closeWifiPrompt() {
    root.wifiPrompt = ""
  }
  function applyIdentityOutput(raw) {
    var line = String(raw || "").trim().split("\n")[0]
    var f = line.split("\t")
    if (f.length >= 5 && f[0] === "rotate") {
      var mac = f[1] || "", ip = f[2] || ""
      if (f[4] === "new-ip") root.identityNotice = "New IP " + ip + " · MAC " + mac
      else if (f[4] === "same-ip") root.identityNotice = "New MAC " + mac + " · server kept IP " + ip
      else if (f[4] === "mac-unchanged") root.identityNotice = "Adapter kept its MAC · IP " + ip
      else if (f[4] === "offline") root.identityNotice = "Connection dropped · reconnect Wi-Fi"
      else root.identityNotice = ""
    } else if (line !== "") {
      root.identityNotice = line.charAt(0).toUpperCase() + line.slice(1) + " MAC policy set"
    } else {
      root.identityNotice = "Change cancelled or failed"
    }
  }

  function processRows() {
    var items = Array.isArray(root.moduleData) ? root.moduleData : []
    if (items.length === 0) return [{ glyph: "󰆍", title: "No process data", kind: "value" }]
    var rows = []
    for (var i = 0; i < Math.min(items.length, 8); i++) {
      var p = items[i]
      rows.push({
        glyph: "󰆍", title: String(p.name || "process"),
        caption: "PID " + p.pid + " · " + Number(p.cpu || 0).toFixed(0) + "% CPU · " + Number(p.memory || 0).toFixed(0) + "% MEM",
        kind: "button", actionText: "Stop", act: "kill", arg: String(p.pid)
      })
    }
    return rows
  }

  // Streams are the per-app sliders; the old audio payload was their array.
  function streamRows(items) {
    var rows = []
    var list = Array.isArray(items) ? items : []
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      rows.push({
        glyph: "󰕾", title: String(s.name || "Audio stream"),
        caption: s.muted ? "Muted" : (s.sink ? "Default output" : "Output stream"),
        value: Math.round(Number(s.volume || 0)) + "%",
        kind: "slider", value2: Number(s.volume || 0), max: 150,
        act: s.sink ? "volume" : "volume-stream", arg: s.sink ? "" : String(s.index), sink: s.sink === true
      })
    }
    return rows
  }

  function audioRows() {
    var m = root.moduleData || ({})
    if (Array.isArray(m)) return streamRows(m)
    if (typeof m !== "object" || (!m.outputs && !m.inputs && !m.streams))
      return [{ glyph: "󰕾", title: "No audio streams", kind: "value" }]
    var rows = []
    var outputs = Array.isArray(m.outputs) ? m.outputs : []
    if (outputs.length > 0) {
      rows.push({ kind: "header", title: "Output" })
      for (var o = 0; o < outputs.length; o++) {
        var out = outputs[o]
        rows.push({
          glyph: "󰓃", title: String(out.name || "Output"),
          caption: out.default === true ? "Default output" : "Switch to this output",
          value: Math.round(Number(out.volume || 0)) + "%",
          kind: "select", checked: out.default === true,
          act: "output-default", arg: String(out.index)
        })
      }
    }
    var inputs = Array.isArray(m.inputs) ? m.inputs : []
    if (inputs.length > 0) {
      rows.push({ kind: "header", title: "Input" })
      rows.push({
        glyph: "󰍬", title: "Microphone mute", caption: "Toggle every input mute",
        kind: "toggle", checked: m.muted === true, act: "mic-mute"
      })
      for (var n = 0; n < inputs.length; n++) {
        var inp = inputs[n]
        var isDefault = inp.default === true || inp.index === m.defaultInput
        rows.push({
          glyph: "󰍮", title: String(inp.name || "Input"),
          caption: isDefault ? "Default input" : "Use this input",
          value: Math.round(Number(inp.volume || 0)) + "%",
          kind: "select", checked: isDefault,
          act: "mic-default", arg: String(inp.index)
        })
      }
    }
    var streams = streamRows(m.streams)
    if (streams.length > 0) {
      rows.push({ kind: "header", title: "Apps" })
      rows = rows.concat(streams)
    }
    return rows.length > 0 ? rows : [{ glyph: "󰕾", title: "No audio streams", kind: "value" }]
  }

  function displayRows() {
    var items = Array.isArray(root.moduleData) ? root.moduleData : []
    if (items.length === 0) return [{ glyph: "󰍹", title: "No displays reported", kind: "value" }]
    var rows = []
    for (var i = 0; i < items.length; i++) {
      var d = items[i]
      rows.push({
        glyph: "󰍹", title: String(d.name || "display"),
        caption: (d.width || 0) + " × " + (d.height || 0),
        value: Math.round(Number(d.brightness || 1) * 100) + "%",
        kind: "slider", value2: Math.round(Number(d.brightness || 1) * 100), max: 200,
        act: "display-brightness", arg: String(d.name)
      })
    }
    return rows
  }

  function controlRows() {
    var rows = []
    for (var g = 0; g < root.controlGroups.length; g++) {
      var ids = root.controlGroups[g].ids
      for (var i = 0; i < ids.length; i++) {
        var id = ids[i]
        rows.push({
          glyph: root.glyphFor(id), title: root.moduleName(id),
          caption: root.moduleCaption(id),
          kind: "switch", checked: root.moduleEnabled(id), module: id
        })
      }
    }
    return rows
  }

  function utilityRows() {
    var rows = []
    for (var i = 0; i < root.utilityIds.length; i++) {
      var id = root.utilityIds[i]
      // A module switched off in Controls leaves the panel, the way an
      // uninstalled feature does upstream; Settings still lists it to switch
      // it back on.
      if (id !== "settings" && !root.moduleEnabled(id)) continue
      rows.push({
        glyph: root.glyphFor(id), title: root.moduleName(id),
        caption: root.moduleCaption(id), kind: "action", module: id, chevron: true
      })
    }
    return rows
  }

  // The Settings page opens with the upstream state: the same answer the
  // plugin's update check (bin/check-upstream) gives an external poller.
  function upstreamRow(up) {
    var pinned = up.pinned || "unknown"
    var caption = ""
    if (up.error && !up.latestRelease) caption = "Pinned " + pinned + " · check failed"
    else if (up.updateAvailable) caption = "Update available: " + (up.latestRelease || "newer") + " · " + Number(up.commitsBehind || 0) + " commits behind"
    else caption = "Pinned " + (up.latestRelease || pinned) + " · up to date"
    if (up.stale) caption += " · stale"
    return { glyph: "󰖟", title: "Upstream (Vorssaint)", caption: caption, kind: "action", act: "open-upstream", chevron: true }
  }

  function matchesFilter(values) {
    var needle = root.filterText.trim().toLowerCase()
    if (needle === "") return true
    for (var i = 0; i < values.length; i++)
      if (String(values[i] || "").toLowerCase().indexOf(needle) >= 0) return true
    return false
  }
  function detailRows() {
    var m = root.moduleData || ({})
    var rows = []
    if (root.activeModule === "settings") {
      rows.push({ kind: "header", title: "Warnings" })
      for (const kind in root.warningRules) {
        var rule = root.warningRules[kind]
        rows.push({ kind: "toggle", glyph: "󰀦", title: rule.label, caption: "Show warning",
                    act: "warning-switch", arg: kind, checked: root.stateData.alerts[kind] })
        rows.push({ kind: "action", title: rule.label + " threshold", chevron: true,
                    act: "edit-threshold", arg: kind, value: root.stateData.thresholds[kind] + rule.unit })
      }
      rows.push(root.upstreamRow(m.upstream || ({})))
      rows.push({ kind: "header", title: "Bar" })
      rows.push({
        glyph: "󰋊", title: "Disk left", caption: "Free space in the bar",
        kind: "select", checked: root.barMetric === "disk-free",
        act: "bar-metric", arg: "disk-free",
        value: root.metrics.disk ? root.fmtBytes(root.metrics.disk.free) : ""
      })
      rows.push({
        glyph: "󰘚", title: "Memory", caption: "Used memory in the bar",
        kind: "select", checked: root.barMetric === "memory",
        act: "bar-metric", arg: "memory",
        value: root.metrics.memory ? root.pct(root.metrics.memory.percent) : ""
      })
      rows.push({ kind: "header", title: "Features" })
      for (var i = 0; i < root.catalog.length; i++) {
        var item = root.catalog[i]
        rows.push({
          glyph: root.glyphFor(item.id), title: item.name, caption: item.category,
          kind: "switch", checked: root.moduleEnabled(item.id), module: item.id
        })
      }
      rows.push({ kind: "header", title: "Data" })
      rows.push({ glyph: "󰁁", title: "Export settings", caption: "Excludes clipboard pins and snippets", kind: "action", act: "settings-export", chevron: true })
      return rows
    }
    // Search and the IPC call open this page, not the tab, so it shows the
    // same rows the Processes tab does.
    if (root.activeModule === "processes") return root.processRows()
    if (root.activeModule === "clipboard") {
      var hist = Array.isArray(m.history) ? m.history : []
      var pins = Array.isArray(m.pins) ? m.pins : []
      if (pins.length > 0) {
        rows.push({ kind: "header", title: "Pinned" })
        for (var pn = 0; pn < Math.min(pins.length, 4); pn++)
          rows.push({ glyph: "󰐃", title: String(pins[pn]).replace(/\s+/g, " ").slice(0, 46), caption: "Pinned entry", kind: "button", actionText: "Copy", act: "copy-pin", arg: String(pn) })
      }
      rows.push({ kind: "header", title: "History" })
      if (hist.length === 0) rows.push({ glyph: "󰅇", title: "Clipboard is empty", kind: "value" })
      for (var h = 0; h < Math.min(hist.length, 8); h++)
        rows.push({ glyph: "󰅇", title: String(hist[h]).replace(/\s+/g, " ").slice(0, 46), caption: "Clipboard entry", kind: "button", actionText: "Copy", act: "copy", arg: String(h) })
      rows.push({ glyph: "󰐃", title: "Pin latest", caption: "Keep the newest entry", kind: "action", act: "clipboard-pin", arg: "0" })
      rows.push({ glyph: "󰆴", title: "Clear history", caption: "Keeps pinned entries", kind: "button", actionText: "Clear", act: "clipboard-clear" })
      rows.push({ glyph: "󰌷", title: "Clean links", caption: "Strip tracking parameters from the clipboard", kind: "action", act: "clean-url" })
      return rows
    }
    if (root.activeModule === "shelf") {
      var items = Array.isArray(m.items) ? m.items : []
              rows.push({ kind: "header", title: items.length > 0 ? "Items · " + items.length : "Items" })
      rows.push({ glyph: "󰅇", title: "Paste from clipboard", caption: "Add the clipboard text as an item", kind: "action", act: "shelf-add-current" })
      if (items.length === 0) rows.push({ glyph: "󰉉", title: "Shelf is empty", caption: "Drop files here or paste text", kind: "value" })
      for (var s = 0; s < Math.min(items.length, 8); s++)
        rows.push({ glyph: "󰉉", title: String(items[s]).replace(/\s+/g, " ").slice(0, 42), caption: "Shelf item", kind: "button", actionText: "Copy", act: "shelf-copy", arg: String(s), altText: "Remove", altAct: "shelf-remove", altArg: String(s), altArg2: m.revision })
      if (items.length > 0) {
        rows.push({ glyph: "󰊌", title: "Open first", caption: "Open the newest item", kind: "action", act: "shelf-open", arg: "0" })
        rows.push({ glyph: "󰆴", title: "Clear shelf", caption: "Remove every item", kind: "button", actionText: "Clear", act: "shelf-clear" })
      }
      return rows
    }
    if (root.activeModule === "command-bar") {
      var res = m.results ? m.results : []
      if (res.length === 0) return [{ glyph: "󰆍", title: root.query === "" ? "Type to search" : "No results", caption: "Modules, windows, processes, clipboard", kind: "value" }]
      for (var r = 0; r < Math.min(res.length, 8); r++) {
        var row = res[r]
        rows.push({ glyph: "󰆍", title: row.label, caption: row.value, kind: "action", act: row.action, arg: row.arg, module: row.action === "open-module" ? row.arg : "" })
      }
      return rows
    }
    if (root.activeModule === "fan") {
      if (m.max_temp !== undefined) rows.push({ glyph: "󰈸", title: "Temperature", caption: "Hottest sensor", value: Math.round(Number(m.max_temp)) + "°C", kind: "value" })
      // Live RPM when the fan backend reports it; the mode switch stays below.
      var fans = Array.isArray(m.fans) ? m.fans : []
      for (var fr = 0; fr < fans.length; fr++) {
        var fanRow = fans[fr] || ({})
        rows.push({ glyph: "󰈐", title: String(fanRow.name || fanRow.label || "Fan " + (fr + 1)), caption: "Live speed", value: Number(fanRow.rpm || 0) + " RPM", kind: "value" })
      }
      var modes = ["firmware", "quiet", "balanced", "max", "auto"]
      for (var f = 0; f < modes.length; f++)
        rows.push({ glyph: "󰈐", title: modes[f].charAt(0).toUpperCase() + modes[f].slice(1), caption: "Cooling mode", kind: "action", act: "fan", arg: modes[f] })
      return rows
    }
    if (root.activeModule === "startup") {
      var groups = Array.isArray(m.items) ? m.items : []
      var shown = []
      var onCount = 0
      for (var sg = 0; sg < groups.length; sg++) {
        var entry = groups[sg]
        if (entry.enabled) onCount++
        if (matchesFilter([entry.name, entry.command, entry.source === "hypr" ? "Hyprland" : ""])) shown.push(entry)
      }
      rows.push({ kind: "header", title: groups.length > 0 ? onCount + " of " + groups.length + " on" : "Startup applications" })
      if (m.error) rows.push({ glyph: "󰀦", title: String(m.error), kind: "value" })
      if (shown.length === 0) rows.push({
        glyph: "󰀹", title: groups.length === 0 ? "No startup applications" : "Nothing matches “" + root.filterText.trim() + "”",
        kind: "value"
      })
      for (var sr = 0; sr < shown.length; sr++) {
        var se = shown[sr]
        rows.push({
          glyph: "󰀹", title: String(se.name || se.id),
          caption: (se.source === "hypr" ? "Hyprland · " : "") + String(se.command || ""),
          kind: "toggle", checked: se.enabled === true,
          act: "startup-set", arg: String(se.id), arg2: se.enabled === true ? "off" : "on"
        })
      }
      rows.push({ glyph: "󰋼", title: "Takes effect at next login", caption: "↑↓ move · Enter switch", kind: "value" })
      return rows
    }
    if (root.activeModule === "plugins") {
      var plugins = Array.isArray(m.items) ? m.items : []
      var visible = []
      var enabledPlugins = 0
      for (var pl = 0; pl < plugins.length; pl++) {
        var plugin = plugins[pl]
        if (plugin.enabled) enabledPlugins++
        if (matchesFilter([plugin.name, plugin.id, (plugin.kinds || []).join(" ")])) visible.push(plugin)
      }
      rows.push({ kind: "header", title: plugins.length > 0 ? enabledPlugins + " of " + plugins.length + " on" : "Plugins" })
      if (m.error) rows.push({ glyph: "󰀦", title: String(m.error), kind: "value" })
      if (visible.length === 0) rows.push({
        glyph: "󰐱", title: plugins.length === 0 ? "No plugins" : "Nothing matches “" + root.filterText.trim() + "”",
        kind: "value"
      })
      for (var pr = 0; pr < visible.length; pr++) {
        var p = visible[pr]
        var kinds = Array.isArray(p.kinds) && p.kinds.length > 0 ? " · " + p.kinds.join(", ") : ""
        var removable = p.firstParty !== true && p.id !== "ken.vantage"
        rows.push({
          glyph: "󰐱", title: String(p.name || p.id),
          caption: (p.firstParty === true ? "Omarchy" : "Third-party") + " · " + String(p.id) + kinds + (p.canDisable === false ? " · protected" : ""),
          kind: "toggle", checked: p.enabled === true,
          act: p.canDisable === false ? "" : (p.enabled === true ? "plugin-disable" : "plugin-enable"),
          arg: String(p.id),
          altText: removable ? (root.pendingRemove === p.id ? "Confirm" : "Uninstall") : "",
          altAct: root.pendingRemove === p.id ? "plugin-remove" : "plugin-ask-remove",
          altArg: String(p.id)
        })
      }
      return rows
    }
    if (root.activeModule === "screentime") {
      var st = root.moduleData || ({})
      if (st.error) rows.push({ glyph: "󰀦", title: String(st.error), kind: "value" })
      rows.push({ kind: "header", title: "Today · " + (st.todayTotalText || "0m") })
      var stGoal = st.goal
      if (stGoal) {
        rows.push({
          glyph: "󰥔", title: "Daily goal · " + String(stGoal.goalText || ""),
          caption: stGoal.reached ? "Daily goal reached" : String(stGoal.remainingText || "") + " left of " + String(stGoal.goalText || "") + " goal",
          value: String(stGoal.pct || 0) + "%", kind: "value"
        })
      }
      var stApps = Array.isArray(st.apps) ? st.apps : []
      if (stApps.length === 0) rows.push({ glyph: "󰥔", title: "No screen time yet", caption: "Focus any window to start tracking", kind: "value" })
      for (var sa = 0; sa < stApps.length; sa++) {
        var stApp = stApps[sa] || ({})
        rows.push({ glyph: "󰥔", title: String(stApp.name || stApp.app || ""), caption: String(stApp.pct || 0) + "% of today", value: String(stApp.timeText || ""), kind: "value" })
      }
      rows.push({ kind: "header", title: "Daily goal" })
      var stGoalOptions = Array.isArray(st.goalOptions) ? st.goalOptions : [0, 4, 6, 8]
      for (var sg = 0; sg < stGoalOptions.length; sg++) {
        var goalHour = Number(stGoalOptions[sg])
        rows.push({
          glyph: "󰔟", title: goalHour === 0 ? "Off" : goalHour + "h",
          caption: goalHour === 0 ? "No daily goal" : "Daily screen time goal",
          kind: "select", checked: Number(st.dailyGoalHours || 0) === goalHour,
          act: "screentime-goal", arg: String(goalHour)
        })
      }
      rows.push({ kind: "header", title: "Last 7 days · " + (st.weekTotalText || "0m") })
      var stWeek = Array.isArray(st.week) ? st.week : []
      for (var sw = 0; sw < stWeek.length; sw++) {
        var stDay = stWeek[sw] || ({})
        rows.push({ glyph: stDay.isToday ? "󰃰" : "󰃭", title: String(stDay.label || "") + " · " + String(stDay.key || "").slice(5), caption: stDay.isToday ? "Today" : "", value: String(stDay.text || ""), kind: "value" })
      }
      rows.push({ kind: "header", title: "Insights" })
      var stInsights = Array.isArray(st.insights) ? st.insights : []
      for (var si = 0; si < stInsights.length; si++) {
        var stInsight = stInsights[si] || ({})
        rows.push({ glyph: "󰋼", title: String(stInsight.label || ""), value: String(stInsight.value || ""), kind: "value" })
      }
      var stYear = st.year || ({})
      rows.push({ kind: "header", title: "Year " + String(stYear.year || "") + " · " + String(stYear.totalText || "0h") })
      rows.push({ glyph: "󰃭", title: "Active months", caption: "Months with recorded time", value: String(stYear.monthsActive || 0) + " of 12", kind: "value" })
      if (stYear.prevAllowed) rows.push({ glyph: "󰃫", title: "Previous year", caption: "Show an earlier year", kind: "action", act: "screentime-year-prev", chevron: true })
      if (stYear.nextAllowed) rows.push({ glyph: "󰃭", title: "Next year", caption: "Show a later year", kind: "action", act: "screentime-year-next", chevron: true })
      var stMonths = Array.isArray(stYear.months) ? stYear.months : []
      for (var sm = 0; sm < stMonths.length; sm++) {
        var stMonth = stMonths[sm] || ({})
        rows.push({ glyph: "󰃭", title: String(stMonth.label || ""), caption: String(stMonth.bar || ""), value: String(stMonth.hours || "0h"), kind: "value" })
      }
      var stFacts = Array.isArray(stYear.facts) ? stYear.facts : []
      if (stFacts.length === 0) rows.push({ glyph: "󰃭", title: "No screen time in " + String(stYear.year || "this year"), kind: "value" })
      else {
        rows.push({ kind: "header", title: "Insights " + String(stYear.year || "") })
        for (var sf = 0; sf < stFacts.length; sf++) {
          var stFact = stFacts[sf] || ({})
          rows.push({ glyph: String(stFact.glyph || "󰋼"), title: String(stFact.label || ""), caption: String(stFact.value || "") + " · " + String(stFact.sub || ""), kind: "value" })
        }
      }
      rows.push({ kind: "header", title: "Tracking" })
      rows.push({ glyph: "󰀦", title: "Ignored apps", caption: "These apps do not count toward screen time", kind: "value" })
      var stIgnored = Array.isArray(st.ignored) ? st.ignored : []
      if (stIgnored.length === 0) rows.push({ glyph: "󰥔", title: "No ignored apps", kind: "value" })
      for (var si2 = 0; si2 < stIgnored.length; si2++)
        rows.push({ glyph: "󰅖", title: String(stIgnored[si2]), caption: "Ignored app", kind: "button", actionText: "Remove", act: "screentime-ignore-remove", arg: String(stIgnored[si2]) })
      rows.push({ glyph: "󰐕", title: "Add ignored app", caption: "Hide an app from screen time", kind: "action", act: "screentime-ignore-ask", chevron: true })
      rows.push({ glyph: "󰑕", title: "App aliases", caption: "Rename one app to another, for example zen=browser", kind: "value" })
      var stPairs = Array.isArray(st.aliasPairs) ? st.aliasPairs : []
      if (stPairs.length === 0) rows.push({ glyph: "󰥔", title: "No aliases", kind: "value" })
      for (var sp2 = 0; sp2 < stPairs.length; sp2++) {
        var stPair = stPairs[sp2] || ({})
        rows.push({ glyph: "󰑕", title: String(stPair.from || "") + " → " + String(stPair.to || ""), caption: "App alias", kind: "button", actionText: "Remove", act: "screentime-alias-remove", arg: String(stPair.from || "") })
      }
      rows.push({ glyph: "󰐕", title: "Add alias", caption: "Type app=new name", kind: "action", act: "screentime-alias-ask", chevron: true })
      rows.push({ kind: "header", title: "Data" })
      rows.push({
        glyph: "󰜺", title: root.pendingScreen === "reset" ? "Confirm reset today" : "Reset today",
        caption: root.pendingScreen === "reset" ? "Tap confirm to clear today's time" : "Clear today's time. Past days stay.",
        kind: "button", actionText: root.pendingScreen === "reset" ? "Confirm" : "Reset",
        actionDanger: root.pendingScreen === "reset",
        act: root.pendingScreen === "reset" ? "screentime-reset" : "screentime-reset-ask",
        altText: root.pendingScreen === "reset" ? "Cancel" : "", altAct: "screentime-cancel"
      })
      rows.push({
        glyph: "󰆴", title: root.pendingScreen === "wipe" ? "Confirm wipe all history" : "Wipe all history",
        caption: root.pendingScreen === "wipe" ? "Tap confirm to delete all history. No undo." : "Delete all recorded screen time. No undo.",
        kind: "button", actionText: root.pendingScreen === "wipe" ? "Confirm wipe" : "Wipe all",
        actionDanger: root.pendingScreen === "wipe",
        act: root.pendingScreen === "wipe" ? "screentime-wipe" : "screentime-wipe-ask",
        altText: root.pendingScreen === "wipe" ? "Cancel" : "", altAct: "screentime-cancel"
      })
      return rows
    }
    if (root.activeModule === "quick-toggles") {
      var toggles = Array.isArray(m.toggles) ? m.toggles : []
      rows.push({ kind: "header", title: "Quick toggles" })
      if (toggles.length === 0) rows.push({ glyph: "󰒓", title: "No toggles", kind: "value" })
      for (var t = 0; t < toggles.length; t++) {
        var toggle = toggles[t]
        rows.push({
          glyph: "󰒓", title: String(toggle.label || toggle.id),
          caption: String(toggle.value || ""), value: String(toggle.value || ""),
          kind: "action", act: "quick-toggle", arg: String(toggle.id)
        })
      }
      return rows
    }
    if (root.activeModule === "snippets") {
      var snippets = Array.isArray(m.items) ? m.items : []
      rows.push({ kind: "header", title: "Snippets" })
      if (snippets.length === 0) return [{ glyph: "󰅇", title: "No snippets yet", kind: "value" }]
      for (var sn = 0; sn < Math.min(snippets.length, 8); sn++) {
        var snippet = snippets[sn]
        rows.push({
          glyph: "󰅇", title: String(snippet.label || "Snippet"),
          caption: String(snippet.text || "").replace(/\s+/g, " ").slice(0, 46),
          kind: "button", actionText: "Copy", act: "snippet-copy", arg: String(sn)
        })
      }
      return rows
    }
    if (root.activeModule === "cleanup") {
      var targets = Array.isArray(m.targets) ? m.targets : []
      rows.push({ glyph: "󰃢", title: "Cache folders", caption: "Space this cleaner can take back", value: String(m.totalText || "—"), kind: "value" })
      rows.push({ glyph: "󰅚", title: "Clear deletes the files in a folder", caption: "Caches rebuild themselves; no document is touched", kind: "value" })
      for (var c = 0; c < targets.length; c++) {
        var target = targets[c]
        rows.push({
          glyph: "󰃢", title: String(target.label || target.id),
          caption: String(target.path || ""), value: String(target.sizeText || "—"),
          kind: "button", actionText: "Clear", act: "clean", arg: String(target.id)
        })
      }
      return rows
    }
    if (root.activeModule === "ports") {
      var ports = Array.isArray(m.items) ? m.items : []
      rows.push({ kind: "header", title: "Listening" })
      if (ports.length === 0) return [{ glyph: "󰈀", title: "No listening ports", kind: "value" }]
      for (var pt = 0; pt < Math.min(ports.length, 10); pt++) {
        var port = ports[pt]
        // ss hides the owner of another user's socket unless it runs as root.
        // Say that instead of "unknown", and offer no Stop there.
        var known = Number(port.pid) > 0
        var portRow = {
          glyph: "󰈀", title: ":" + port.port + "/" + port.proto,
          caption: known ? String(port.process || "process") + " · PID " + port.pid
                         : "Owner hidden · needs root",
          value: String(port.address || ""), kind: "value"
        }
        if (known) {
          portRow.kind = "button"
          portRow.actionText = "Stop"
          portRow.act = "port-kill"
          portRow.arg = String(port.pid)
        }
        rows.push(portRow)
      }
      return rows
    }
    if (root.activeModule === "apps") {
      var apps = Array.isArray(m.items) ? m.items : []
      rows.push({ kind: "header", title: "Open apps" })
      if (apps.length === 0) return [{ glyph: "󰅖", title: "No open apps", kind: "value" }]
      for (var ap = 0; ap < Math.min(apps.length, 10); ap++) {
        var app = apps[ap]
        rows.push({
          glyph: "󰅖", title: String(app.class || "app"),
          caption: Number(app.count || 0) + (Number(app.count || 0) === 1 ? " window" : " windows"),
          kind: "button", actionText: "Quit", act: "quit-app", arg: String(app.class)
        })
      }
      rows.push({ kind: "header", title: "All" })
      rows.push({ glyph: "󰅖", title: "Quit all", caption: "Close every open app", kind: "button", actionText: "Quit all", act: "quit-all-apps" })
      return rows
    }
    if (root.activeModule === "input") {
      rows.push({ kind: "header", title: "Pointer" })
      if (m.available === false) rows.push({ glyph: "󰍽", title: "Unavailable", caption: "Hyprland did not answer", kind: "value" })
      rows.push({ glyph: "󰍽", title: "Pointer acceleration", caption: "Off gives 1:1 mouse movement", kind: "toggle", checked: m.accel === true, act: "input-toggle", arg: "accel" })
      rows.push({ glyph: "󰍽", title: "Natural scroll", caption: "Scroll direction", kind: "toggle", checked: m.natural === true, act: "input-toggle", arg: "natural" })
      return rows
    }
    if (root.activeModule === "window-layout") {
      rows.push({ kind: "header", title: "Layouts" })
      rows.push({ glyph: "󰆓", title: "Save current layout", caption: "Remember where the open windows sit", kind: "action", act: "layout-save" })
      rows.push({
        glyph: "󰑮", title: "Restore saved layout",
        caption: m.saved && m.saved.at ? "Saved " + Number((m.saved.windows || []).length) + " windows" : "Nothing saved yet",
        kind: "action", act: "layout-restore"
      })
      return rows
    }
    if (root.activeModule === "pods") {
      var pods = Array.isArray(m) ? m : []
      if (pods.length === 0) return [{ glyph: "󰏖", title: "No containers", kind: "value" }]
      for (var p = 0; p < Math.min(pods.length, 8); p++) {
        var pod = pods[p]
        rows.push({ glyph: "󰏖", title: String(pod.Names || pod.Id || "container").slice(0, 22), caption: String(pod.Image || ""), value: String(pod.Status || pod.State || ""), kind: "value" })
      }
      return rows
    }
    if (root.activeModule === "gpu-boot") {
      var gpuProfile = (root.metrics && root.metrics.gpu && root.metrics.gpu.profile) ? String(root.metrics.gpu.profile) : "intel"
      rows.push({ glyph: "󰢮", title: "Active profile", caption: "Chosen by the boot entry for this boot", value: gpuProfile === "amd" ? "AMD" : "Intel only", kind: "value" })
      rows.push({ kind: "header", title: "Switch profile" })
      if (gpuProfile === "amd")
        rows.push({ glyph: "󰢮", title: "Intel only", caption: "Reboot on the Intel GPU; your open apps reopen after login", kind: "button", actionText: "Reboot", act: "gpu-profile", arg: "intel" })
      else
        rows.push({ glyph: "󰢮", title: "AMD GPU", caption: "Reboot with the Radeon enabled; your open apps reopen after login", kind: "button", actionText: "Reboot", act: "gpu-profile", arg: "amd" })
      rows.push({ glyph: "󰒓", title: "Boot entries", caption: "Omarchy/linux-t2 (Intel) and Omarchy/linux-t2-amd (AMD)", kind: "value" })
      return rows
    }
    return [{ glyph: root.glyphFor(root.activeModule), title: "No data", kind: "value" }]
  }

  // ---------------------------------------------------------------- actions
  function refresh(rescan) {
    stateProc.running = true
    metricsProc.running = true
    refreshTab()
    if (rescan === true && root.networkVisible) {
      root.refreshWifiStatus()
      root.readWifiNetworks(true)
    }
  }
  function refreshTab() {
    if (root.activeModule !== "") {
      if (root.activeModule !== "gpu-boot") loadModule(root.activeModule)
      return
    }
    var id = root.tabs[root.activeTab].id
    if (id === "network" || id === "processes" || id === "audio" || id === "display") loadModule(id)
  }
  function currentRequestId() {
    if (root.activeModule !== "") return root.activeModule
    var tab = root.tabs[root.activeTab]
    return tab ? tab.id : ""
  }
  function loadModule(id) {
    if (id === "network") {
      networkDetailsProc.running = true
      return
    }
    if (id === "screentime") {
      root.dataRequest = id
      dataProc.command = ["/usr/bin/python3", root.corePath, "data", "screentime", String(root.screenYearOffset)]
      dataProc.running = true
      return
    }
    root.dataRequest = id
    dataProc.command = ["/usr/bin/python3", root.corePath, "data", id]
    dataProc.running = true
  }
  function openModule(id) {
    if (id === "network") {
      root.selectTab(1)
      return
    }
    root.thresholdKind = ""
    root.activeModule = id
    root.selectedIndex = 0
    root.query = ""
    root.filterText = ""
    root.pendingRemove = ""
    root.moduleNotice = ""
    root.pendingScreen = ""
    root.screenInputMode = ""
    root.screenInput = ""
    root.screenYearOffset = 0
    root.moduleData = ({})
    if (id === "settings" && !root.stateData.alerts) stateProc.running = true
    if (id !== "gpu-boot") root.loadModule(id)
  }
  function openWarningSettings(kind) {
    root.openModule("settings")
    root.thresholdKind = kind
  }
  function saveWarningSetting(section, kind, value) {
    if (alertProc.running) return
    alertProc.command = ["/usr/bin/python3", root.corePath, "set", section, kind, String(value)]
    alertProc.running = true
  }
  function revealRow(scroll, row) {
    if (!row) return
    var top = scroll.contentY
    if (row.y < top || row.height > scroll.height) top = row.y
    else if (row.y + row.height > top + scroll.height) top = row.y + row.height - scroll.height
    scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, top))
  }
  function closeModule() {
    root.thresholdKind = ""
    root.activeModule = ""
    root.selectedIndex = 0
    root.dataRequest = ""
    root.filterText = ""
    root.pendingRemove = ""
    root.moduleNotice = ""
    root.pendingScreen = ""
    root.screenInputMode = ""
    root.screenInput = ""
    root.screenYearOffset = 0
    root.moduleData = ({})
    root.refreshTab()
  }
  function refreshModule() {
    if (root.activeModule !== "") root.loadModule(root.activeModule)
    else root.refresh()
  }
  function closeForPopoutSwitch() { root.close() }
  function toggleModule(id) {
    toggleProc.command = ["/usr/bin/python3", root.corePath, "toggle", id]
    toggleProc.running = true
  }
  function setBarMetric(value) {
    if (root.hostWidget && root.hostWidget.setBarMetric) root.hostWidget.setBarMetric(value)
    root.refresh()
  }
  function screentimeService() {
    if (root.bar && root.bar.shell && typeof root.bar.shell.serviceFor === "function")
      return root.bar.shell.serviceFor("ken.vantage")
    return null
  }
  function pushScreenPrefs(parsed) {
    var svc = root.screentimeService()
    if (!svc || typeof svc.setTrackingPrefs !== "function" || !parsed) return
    var pairs = Array.isArray(parsed.aliasPairs) ? parsed.aliasPairs : []
    var aliases = []
    for (var i = 0; i < pairs.length; i++)
      aliases.push(String(pairs[i].from || "") + "=" + String(pairs[i].to || ""))
    svc.setTrackingPrefs(String(parsed.ignoredApps || ""), aliases.join(", "))
  }
  function submitScreenInput() {
    var text = String(root.screenInput || "").trim()
    var mode = root.screenInputMode
    root.screenInputMode = ""
    root.screenInput = ""
    if (text === "") return
    if (mode === "ignore") root.runAction("screentime-ignore-add", text)
    else if (mode === "alias") root.runAction("screentime-alias-add", text)
  }
  function runAction(name, arg, arg2) {
    if (name === "plugin-ask-remove") {
      root.pendingRemove = String(arg || "")
      root.refreshModule()
      return
    }
    if (name === "screentime-ignore-ask") {
      root.screenInputMode = "ignore"
      root.screenInput = ""
      root.refreshModule()
      return
    }
    if (name === "screentime-alias-ask") {
      root.screenInputMode = "alias"
      root.screenInput = ""
      root.refreshModule()
      return
    }
    if (name === "screentime-reset-ask") { root.pendingScreen = "reset"; root.refreshModule(); return }
    if (name === "screentime-wipe-ask") { root.pendingScreen = "wipe"; root.refreshModule(); return }
    if (name === "screentime-cancel") { root.pendingScreen = ""; root.refreshModule(); return }
    if (name === "screentime-year-prev") { root.screenYearOffset = root.screenYearOffset + 1; root.refreshModule(); return }
    if (name === "screentime-year-next") { root.screenYearOffset = Math.max(0, root.screenYearOffset - 1); root.refreshModule(); return }
    if (name === "screentime-goal") root.pendingScreen = ""
    if (name === "screentime-reset" || name === "screentime-wipe") {
      root.pendingScreen = ""
      var screenSvc = root.screentimeService()
      if (screenSvc) {
        if (name === "screentime-reset" && typeof screenSvc.resetToday === "function") screenSvc.resetToday()
        else if (name === "screentime-wipe" && typeof screenSvc.resetAll === "function") screenSvc.resetAll()
        else screenSvc = null
        if (screenSvc) {
          root.moduleNotice = ""
          root.refreshModule()
          screenRefreshTimer.restart()
          return
        }
      }
    }
    if (name === "plugin-remove") root.pendingRemove = ""
    root.moduleNotice = ""
    var command = ["/usr/bin/python3", root.corePath, "action", name]
    var args = Array.isArray(arg) ? arg : [arg, arg2]
    for (var i = 0; i < args.length; i++)
      if (args[i] !== undefined && args[i] !== null && String(args[i]) !== "") command.push(String(args[i]))
    actionProc.command = command
    actionProc.running = true
  }
  function localShelfPath(value) {
    var s = String(value || "")
    if (s.indexOf("file://") === 0) {
      s = s.slice(7)
      try { s = decodeURIComponent(s) } catch (error) {}
    }
    return s
  }
  function addShelfText(value) {
    var text = String(value || "")
    if (text.trim() === "") return
    root.runAction("shelf-add", text)
  }
  function selectTab(index) {
    root.activeTab = Math.max(0, Math.min(root.tabs.length - 1, index))
    root.activeModule = ""
    root.thresholdKind = ""
    root.selectedIndex = 0
    root.keyboardCursor = false
    root.dataRequest = ""
    root.moduleData = ({})
    root.refreshTab()
  }
  function activateRow(row) {
    if (!row || row.kind === "header") return
    if (row.act === "wifi-radio") root.runWifi([(root.wifiStatus || {}).radio === "on" ? "off" : "on"])
    else if (row.act === "wifi-scan") root.readWifiNetworks(true)
    else if (row.act === "wifi-connect") root.askWifi(row.arg)
    else if (row.act === "wifi-band") root.cycleWifiBand()
    else if (row.act === "wifi-disconnect") {
      var wifiDev = (root.wifiStatus || {}).device || ""
      root.runWifi(wifiDev === "" ? ["disconnect"] : ["disconnect", wifiDev])
    }
    else if (row.act === "open-router") root.runAction("open-router")
    else if (row.kind === "switch") root.toggleModule(row.module)
    else if (row.act === "dns") root.applyDns(row.arg)
    else if (row.act === "identity") root.applyIdentity(row.arg)
    else if (row.act === "bar-metric") root.setBarMetric(row.arg)
    else if (row.act === "warning-settings") root.openWarningSettings(row.arg)
    else if (row.act === "edit-threshold") root.thresholdKind = row.arg
    else if (row.act === "warning-switch") root.saveWarningSetting("alerts", row.arg, !row.checked)
    else if (row.module) root.openModule(row.module)
    else if (row.act) root.runAction(row.act, row.arg, row.arg2)
  }
  function toggleGroup(title) {
    var next = Object.assign({}, root.collapsedGroups)
    next[title] = next[title] !== true
    root.collapsedGroups = next
  }
  function moveSelection(delta) {
    var list = root.rows()
    if (list.length === 0) return
    root.keyboardCursor = true
    var i = root.selectedIndex
    // Section labels are rows too, but Enter on them does nothing; step over.
    for (var step = 0; step < list.length; step++) {
      i = Math.max(0, Math.min(list.length - 1, i + delta))
      if (i === 0 || i === list.length - 1 || list[i].kind !== "header") break
    }
    root.selectedIndex = i
  }
  function activateSelection() {
    var list = root.rows()
    if (list.length === 0) return
    root.activateRow(list[Math.min(root.selectedIndex, list.length - 1)])
  }

  // ---------------------------------------------------------------- processes
  Process {
    id: stateProc
    command: ["/usr/bin/python3", root.corePath, "state"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text))
          root.stateData = parsed.state || ({})
          root.catalog = parsed.modules || []
          root.warningRules = parsed.alertRules || ({})
        } catch (error) {}
      }
    }
  }
  Process {
    id: metricsProc
    command: ["/usr/bin/python3", root.corePath, "metrics"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text))
          root.metrics = parsed
          // The bar shows the same reading, so it needs no Python call of its own.
          if (root.hostWidget) root.hostWidget.metrics = parsed
          if (typeof parsed.cpu_percent === "number") {
            var cpu = root.cpuHistory.slice(-29)
            cpu.push(parsed.cpu_percent)
            root.cpuHistory = cpu
          }
          var mem = root.memHistory.slice(-29)
          mem.push(Number(parsed.memory && parsed.memory.percent ? parsed.memory.percent : 0))
          root.memHistory = mem
        } catch (error) { root.metrics = ({}) }
      }
    }
  }
  Process {
    id: dataProc
    stdout: StdioCollector {
      onStreamFinished: {
        if (root.dataRequest !== root.currentRequestId()) return
        try {
          var parsed = JSON.parse(String(text))
          // Same answer (the usual poll): keep the old object so the list is not
          // rebuilt under a slider that is being dragged.
          if (JSON.stringify(parsed) !== JSON.stringify(root.moduleData)) root.moduleData = parsed
          if (root.dataRequest === "screentime") root.pushScreenPrefs(parsed)
        } catch (error) { root.moduleData = ({}) }
      }
    }
  }
  Process { id: toggleProc; onExited: root.refresh() }
  Process {
    id: actionProc
    stdout: StdioCollector { id: actionOutput }
    onExited: function(code) {
      try {
        var result = JSON.parse(String(actionOutput.text))
        if (code !== 0 || result.ok === false) root.moduleNotice = String(result.error || "Action failed")
        else if (root.activeModule === "startup" || root.activeModule === "plugins" || root.activeModule === "screentime") root.moduleNotice = ""
      } catch (error) {}
      root.refreshModule()
    }
  }
  Timer {
    id: screenRefreshTimer
    interval: 2500
    repeat: false
    onTriggered: root.refreshModule()
  }
  Process {
    id: alertProc
    stdout: StdioCollector { id: alertOutput }
    onExited: function(code) {
      try {
        var result = JSON.parse(String(alertOutput.text))
        if (code !== 0 || !result.alerts || !result.thresholds) throw new Error(result.error)
        root.stateData = result
        if (command[3] === "thresholds" && command[4] === root.thresholdKind) root.thresholdKind = ""
        root.warningNotice = ""
        metricsProc.running = true
        if (root.hostWidget) root.hostWidget.refreshMetrics()
      } catch (error) {
        root.warningNotice = "Could not save warning settings"
      }
    }
  }
  Process {
    id: dnsProc
    stdout: StdioCollector {
      onStreamFinished: {
        root.networkNotice = String(text).trim() === "" ? "DNS change cancelled or failed" : ""
      }
    }
    onExited: { root.dnsBusy = false; root.reloadNetworkIfVisible() }
  }
  Process {
    id: identityProc
    stdout: StdioCollector { onStreamFinished: root.applyIdentityOutput(String(text)) }
    onExited: root.reloadNetworkIfVisible()
  }
  Process {
    id: networkDetailsProc
    command: ["/usr/bin/python3", root.corePath, "data", "network-details"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.networkDetails = JSON.parse(String(text)) } catch (error) {}
      }
    }
  }
  Process {
    id: wifiStatusProc
    property bool discard: false
    command: ["timeout", "3s", "omarchy-network-wifi", "--json", "status"]
    stdout: StdioCollector { id: wifiStatusOutput }
    onExited: function(code) {
      if (discard) {
        root.refreshWifiStatus()
        return
      }
      try {
        if (code !== 0) throw new Error()
        root.applyWifiStatus(JSON.parse(String(wifiStatusOutput.text)))
      } catch (error) {
        if (root.wifiStatus === null) root.wifiStatus = ({})
      }
    }
  }
  Process {
    id: wifiNetworksProc
    readonly property bool scanRequest: command[4] === "scan"
    readonly property bool scanning: running && scanRequest
    property bool scanFailed: false
    stdout: StdioCollector { id: wifiNetworksOutput }
    onExited: function(code) {
      var wifi = root.wifiStatus || ({})
      if (wifi.radio !== "on") return
      if (wifi.device !== command[command.length - 1]) {
        root.readWifiNetworks(false)
        return
      }
      try {
        if (code !== 0) throw new Error()
        var networks = JSON.parse(String(wifiNetworksOutput.text))
        if (!Array.isArray(networks)) throw new Error()
        if (JSON.stringify(networks) !== JSON.stringify(root.wifiNetworks)) root.wifiNetworks = networks
      } catch (error) {
        if (scanRequest) scanFailed = true
      }
      if (root.wifiScanPending || (!scanRequest && Date.now() - root.lastWifiScan >= 30000))
        root.readWifiNetworks(true)
    }
  }
  // Connection and radio actions stay independent of the Wi-Fi scan.
  // Keep passphrases on stdin so they never show up in the process list.
  Process {
    id: wifiProc
    stdinEnabled: true
    property string secret: ""
    readonly property string joinTarget: running && command[2] === "connect" ? command[command.length - 1] : ""
    stdout: StdioCollector { id: wifiOutput }
    stderr: StdioCollector { id: wifiErr; waitForEnd: true }
    onStarted: {
      if (secret !== "") write(secret + "\n")
      secret = ""
    }
    onExited: function(code) {
      var err = String(wifiErr.text || "").trim()
      var action = command[2]
      var statusReceived = false
      if (code === 0) {
        root.wifiNotice = ""
        if (action === "connect") root.wifiPrompt = ""
        // Band changes return band metadata. Other actions return link status.
        if (action !== "band") {
          try {
            var status = JSON.parse(String(wifiOutput.text))
            root.applyWifiStatus(status)
            statusReceived = true
          } catch (error) {}
        }
        root.readWifiNetworks(false)
      } else if (action === "connect"
          && /secrets were required, but not provided|requires credentials \(pass --password-stdin or --identity\)/i.test(err)) {
        var ssid = command[command.length - 1]
        root.wifiPrompt = ssid
        root.wifiNotice = "Password needed for " + ssid
      } else {
        root.wifiNotice = err === "" ? "Wi-Fi change failed" : err.split("\n").pop()
      }
      if (!statusReceived) root.refreshWifiStatus()
      if (root.wifiScanPending) root.readWifiNetworks(true)
      if (root.networkVisible) networkDetailsProc.running = true
    }
  }
  // The action can outlive the view (a polkit prompt is slow): load the fresh
  // state only if the Network list is still the page on screen.
  function reloadNetworkIfVisible() {
    if (!root.networkVisible) return
    networkDetailsProc.running = true
    root.refreshWifiStatus()
  }
  Process {
    id: searchProc
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.moduleData = JSON.parse(String(text)) } catch (error) { root.moduleData = ({ results: [] }) }
      }
    }
  }
  function search(value) {
    root.query = value
    if (String(value).trim() === "") { root.moduleData = ({ results: [] }); return }
    searchProc.command = ["/usr/bin/python3", root.corePath, "search", String(value)]
    searchProc.running = true
  }

  // A metrics read costs about a third of a second of CPU, and the module
  // refresh re-runs Python, so both run on a slow beat. Open, tab switch and
  // any action still refresh at once.
  Timer { interval: 10000; repeat: true; running: root.opened; onTriggered: metricsProc.running = true }
  Timer { interval: 20000; repeat: true; running: root.opened && root.activeModule !== ""; onTriggered: root.refreshModule() }
  Timer { interval: 10000; repeat: true; running: root.networkVisible; onTriggered: root.refreshWifiStatus() }
  // Streams start and stop on their own; the mixer tab must follow them, or it
  // shows the list from whenever the tab was opened.
  Timer {
    interval: 6000
    repeat: true
    running: root.opened && root.activeModule === "" && root.tabs[root.activeTab] && root.tabs[root.activeTab].id === "audio"
    onTriggered: if (!dataProc.running) root.loadModule("audio")
  }

  onOpenedChanged: if (root.opened) root.refresh()
  onNetworkVisibleChanged: {
    if (!root.networkVisible) {
      root.wifiScanPending = false
      return
    }
    root.refreshWifiStatus()
    root.readWifiNetworks(false)
  }

  // ---------------------------------------------------------------- widgets
  component VsSwitch: Item {
    id: sw
    property bool checked: false
    width: Style.space(38)
    height: Style.space(20)
    Rectangle {
      id: track
      anchors.fill: parent
      radius: root.cardRadius
      color: sw.checked ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.16) : root.cardFill
      border.width: 1
      border.color: sw.checked ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.75) : root.cardBorder
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }
      Rectangle {
        width: parent.height - Style.space(8)
        height: width
        radius: root.cardRadius
        y: Style.space(4)
        x: sw.checked ? parent.width - width - Style.space(4) : Style.space(4)
        color: sw.checked ? root.blue : root.dim
        Behavior on x { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      }
    }
  }

  component SectionLabel: Row {
    id: labelRow
    property string label: ""
    spacing: Style.space(6)
    Rectangle {
      width: Style.space(2)
      height: Style.space(10)
      radius: 1
      color: root.blue
      anchors.verticalCenter: parent.verticalCenter
    }
    Text {
      text: labelRow.label
      color: root.dim
      font.family: root.uiFont
      font.pixelSize: Style.font.caption
      font.weight: Font.DemiBold
      font.letterSpacing: 0.8
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  component StatTile: Rectangle {
    id: tile
    property string label: ""
    property string glyph: ""
    property string value: ""
    radius: root.cardRadius
    color: root.tileFill
    border.width: 1
    border.color: root.cardBorder
    implicitHeight: Style.space(54)

    Column {
      anchors.centerIn: parent
      spacing: Style.space(2)
      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(4)
        Text {
          text: tile.glyph
          color: root.dim
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
        Text {
          text: tile.label
          color: root.dim
          font.family: root.uiFont
          font.pixelSize: Style.font.caption
          font.weight: Font.Medium
        }
      }
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.value
        color: root.ink
        font.family: root.uiFont
        font.pixelSize: Style.font.heading
        font.weight: Font.DemiBold
      }
    }
  }

  component Spark: Canvas {
    id: spark
    property var values: []
    height: Style.space(16)
    onValuesChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var list = spark.values || []
      if (list.length < 2) return
      var lo = Math.min.apply(null, list)
      var hi = Math.max.apply(null, list)
      var span = hi - lo
      // A flat metric would otherwise collapse into the rule this used to
      // look like; give it a floor so the line sits mid-height instead.
      if (span < 0.5) span = 0.5
      ctx.beginPath()
      for (var i = 0; i < list.length; i++) {
        var x = width * i / (list.length - 1)
        var y = height - 1 - ((Number(list[i]) - lo) / span) * (height - 2)
        if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
      }
      ctx.globalAlpha = 0.85
      ctx.strokeStyle = root.blue
      ctx.lineWidth = 1
      ctx.lineJoin = "round"
      ctx.stroke()
    }
  }

  component Bar: Item {
    id: bar
    property real percent: 0
    width: Style.space(96)
    height: Style.space(5)
    Rectangle {
      anchors.fill: parent
      radius: root.cardRadius
      color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.14)
    }
    Rectangle {
      width: Math.max(2, parent.width * Math.max(0, Math.min(1, bar.percent / 100)))
      height: parent.height
      radius: root.cardRadius
      color: root.blue
    }
  }

  component UsageRow: Item {
    id: usage
    property string glyph: ""
    property string title: ""
    property real percent: 0
    property string detail: ""
    property var spark: []
    width: parent ? parent.width : 0
    height: usageRow.height + (spark.length > 1 ? Style.space(20) : 0)

    Row {
      id: usageRow
      width: parent.width
      spacing: Style.space(8)
      Text {
        width: Style.space(16)
        text: usage.glyph
        color: root.dim
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        width: Style.space(64)
        text: usage.title
        color: root.ink
        font.family: root.uiFont
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }
      Bar {
        width: Math.max(Style.space(40), parent.width - Style.space(16) - Style.space(64) - usageValue.width - Style.space(24))
        percent: usage.percent
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        id: usageValue
        width: Style.space(132)
        text: usage.detail
        color: root.dim
        font.family: root.uiFont
        font.pixelSize: Style.font.bodySmall
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        anchors.verticalCenter: parent.verticalCenter
      }
    }
    Spark {
      visible: usage.spark.length > 1
      y: usageRow.height + Style.space(2)
      // Drawn under the bar it describes, not across the value column.
      x: Style.space(96)
      width: Math.max(Style.space(40), parent.width - Style.space(96) - usageValue.width - Style.space(8))
      values: usage.spark
    }
  }

  component ScratchButton: Rectangle {
    id: sb
    property string label: ""
    property string glyph: ""
    property bool primary: false
    property bool danger: false
    property bool enabled: true
    signal clicked()
    height: Style.space(28)
    radius: root.cardRadius
    opacity: sb.enabled ? 1 : 0.36
    readonly property bool hot: sb.enabled && sbMouse.containsMouse
    readonly property color tone: sb.danger ? Commons.Color.urgent : sb.primary ? root.blue : root.ink
    color: sbMouse.pressed ? Qt.rgba(tone.r, tone.g, tone.b, 0.20)
      : sb.hot ? Qt.rgba(tone.r, tone.g, tone.b, 0.12)
      : sb.primary ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.10)
      : root.cardFill
    border.width: 1
    border.color: sb.hot ? Qt.rgba(tone.r, tone.g, tone.b, 0.55)
      : sb.primary ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.40)
      : root.cardBorder
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }
    Row {
      anchors.centerIn: parent
      spacing: Style.space(5)
      Text {
        visible: sb.glyph !== ""
        text: sb.glyph
        color: sb.primary || sb.hot ? sb.tone : root.dim
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        text: sb.label
        color: sb.primary ? root.blue : sb.hot ? sb.tone : root.dim
        font.family: root.uiFont
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
      }
    }
    MouseArea {
      id: sbMouse
      anchors.fill: parent
      enabled: sb.enabled
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: sb.clicked()
    }
  }

  component ActionChip: Rectangle {
    id: chip
    property string label: ""
    property bool danger: false
    signal clicked()
    readonly property bool hot: chipMouse.containsMouse
    readonly property color tone: chip.danger ? Commons.Color.urgent : root.blue
    width: chipLabel.implicitWidth + Style.space(14)
    height: Style.space(22)
    radius: root.cardRadius
    color: chipMouse.pressed ? Qt.rgba(tone.r, tone.g, tone.b, 0.20)
      : chip.hot ? Qt.rgba(tone.r, tone.g, tone.b, 0.12)
      : Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.035)
    border.width: 1
    border.color: chip.hot ? Qt.rgba(tone.r, tone.g, tone.b, 0.45) : root.cardBorder
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }
    Text {
      id: chipLabel
      anchors.centerIn: parent
      text: chip.label
      color: chip.hot ? chip.tone : root.dim
      font.family: root.uiFont
      font.pixelSize: Style.font.bodySmall
      font.weight: Font.Medium
    }
    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: chip.clicked()
    }
  }

  component RowCard: Rectangle {
    id: card
    property var row: ({})
    property int rowIndex: 0
    width: parent ? parent.width : 0
    height: card.row.kind === "header" ? Style.space(22) : body.implicitHeight + Style.space(18)
    radius: root.cardRadius
    color: card.row.kind === "header" ? "transparent"
      : rowMouse.containsMouse ? root.rowHot
      : (root.keyboardCursor && root.selectedIndex === card.rowIndex) ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.12)
      : root.cardFill
    border.width: card.row.kind === "header" ? 0 : 1
    border.color: rowMouse.containsMouse ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.26)
      : (root.keyboardCursor && root.selectedIndex === card.rowIndex) ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.55)
      : root.cardBorder
    // Cache the card as a texture: scrolling a long list then moves pixels
    // instead of repainting every row, which is what made the lists drag.
    layer.enabled: true

    function trigger() {
      if (card.row.kind === "header") return
      if (card.row.act) root.activateRow(card.row)
      else if (card.row.module) root.openModule(card.row.module)
    }

    Row {
      visible: card.row.kind === "header"
      anchors.left: parent.left
      anchors.leftMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)
      Rectangle {
        width: Style.space(2)
        height: Style.space(10)
        radius: 1
        color: root.blue
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        text: String(card.row.title || "").toUpperCase()
        color: root.dim
        font.family: root.uiFont
        font.pixelSize: Style.font.caption
        font.weight: Font.DemiBold
        font.letterSpacing: 0.6
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      enabled: card.row.kind !== "header" && (card.row.act !== "warning-switch" || !alertProc.running)
      hoverEnabled: true
      cursorShape: card.row.kind === "header" ? Qt.ArrowCursor : Qt.PointingHandCursor
      onClicked: card.trigger()
    }

    Row {
      id: body
      visible: card.row.kind !== "header"
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(11)
      anchors.rightMargin: Style.space(11)
      spacing: Style.space(10)

      Text {
        width: Style.space(18)
        text: card.row.glyph || ""
        color: (card.row.kind === "switch" && card.row.checked) || card.row.chevron === true ? root.blue : root.dim
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }

      Column {
        width: Math.max(Style.space(40), parent.width - Style.space(18) - Style.space(10) - tail.width - Style.space(6))
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(1)
        Text {
          width: parent.width
          text: card.row.title || ""
          // Plain text skips Qt's rich-text layout, which is slow on a long list.
          textFormat: Text.PlainText
          color: root.ink
          font.family: root.uiFont
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          wrapMode: card.row.kind === "warning" ? Text.Wrap : Text.NoWrap
          elide: wrapMode === Text.NoWrap ? Text.ElideRight : Text.ElideNone
        }
        Text {
          width: parent.width
          visible: (card.row.caption || "") !== ""
          text: card.row.caption || ""
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.uiFont
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
        }
      }

      Item {
        id: tail
        width: tailRow.implicitWidth
        height: tailRow.implicitHeight
        anchors.verticalCenter: parent.verticalCenter
        Row {
          id: tailRow
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(5)
          PanelSlider {
            visible: card.row.kind === "slider"
            width: Style.space(84)
            bar: root.bar
            value: card.row.value2 || 0
            minimum: 0
            maximum: card.row.max || 150
            integer: true
            step: 5
            onReleased: function(v) {
              if (card.row.sink) root.runAction("volume", Math.round(v))
              else if (card.row.act) root.runAction(card.row.act, card.row.arg, Math.round(v))
            }
          }
          VsSwitch {
            visible: card.row.kind === "switch" || card.row.kind === "toggle"
            checked: card.row.checked === true
            opacity: card.row.act === "warning-switch" && alertProc.running ? 0.5 : 1
          }
          Text {
            visible: card.row.kind === "select" && card.row.checked === true
            text: "✓"
            color: root.blue
            font.family: root.uiFont
            font.pixelSize: Style.font.body
            font.weight: Font.Bold
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            visible: (card.row.value || "") !== ""
            text: card.row.value || ""
            color: root.dim
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }
          ActionChip {
            visible: card.row.kind === "button" && (card.row.actionText || "") !== ""
            label: card.row.actionText || ""
            danger: card.row.actionDanger === true
            onClicked: {
              if (card.row.actionAct) root.runAction(card.row.actionAct,
                card.row.actionArg !== undefined ? card.row.actionArg : card.row.arg, card.row.arg2)
              else root.activateRow(card.row)
            }
          }
          ActionChip {
            visible: (card.row.kind === "button" || card.row.kind === "toggle") && (card.row.altText || "") !== ""
            label: card.row.altText || ""
            danger: true
            onClicked: root.runAction(card.row.altAct, card.row.altArg, card.row.altArg2)
          }
          Text {
            visible: card.row.chevron === true
            text: "›"
            color: root.faint
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            anchors.verticalCenter: parent.verticalCenter
          }
        }
      }
    }
  }

  // One scroll area for the panel lists: same clip, height and scrollbar, and
  // it reports the height it takes so the card can size itself.
  component ScrollList: Flickable {
    id: view
    property Item body: null
    property real maxHeight: Style.space(380)
    width: parent ? parent.width : 0
    height: body ? Math.min(body.implicitHeight, maxHeight) : 0
    implicitHeight: height
    contentWidth: width
    contentHeight: body ? body.implicitHeight : 0
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar {
      id: listBar
      active: view.contentHeight > view.height
      policy: ScrollBar.AsNeeded
      width: Style.space(3)
      background: null
      contentItem: Rectangle {
        implicitWidth: Style.space(3)
        radius: root.cardRadius
        color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.26)
      }
    }
  }

  // ---------------------------------------------------------------- panel
  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root
    bar: root.bar
    open: root.opened
    padding: Style.space(12)
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(332))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(640))

    content: PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      blocked: commandField.activeFocus || filterField.activeFocus || screenField.activeFocus || root.wifiPrompt !== "" || thresholdField.activeFocus || scratchpadField.activeFocus
      onCloseRequested: root.activeModule !== "" ? root.closeModule() : root.close()
      onTextKey: function(text, modifiers) {
        if (root.activeModule === "shelf" && (modifiers & Qt.ControlModifier)
            && (text === "\u0016" || text.toLowerCase() === "v"))
          root.runAction("shelf-add-current")
      }
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveSelection(dy)
        else if (dx !== 0) root.selectTab(root.activeTab + dx)
      }
      onTabRequested: function(direction) { root.selectTab(root.activeTab + direction) }
      onActivateRequested: root.activateSelection()

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        // brand mark, centered, 52x30 like upstream
        Item {
          width: parent.width
          height: Style.space(30)
          Image {
            anchors.centerIn: parent
            source: Qt.resolvedUrl("assets/brandmark.png")
            width: Style.space(52)
            height: Style.space(30)
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
          }
        }

        // section tabs
        Rectangle {
          visible: root.activeModule === ""
          width: parent.width
          height: Style.space(36)
          radius: root.cardRadius
          color: root.cardFill
          border.width: 1
          border.color: root.cardBorder

          Row {
            anchors.fill: parent
            anchors.margins: Style.space(3)
            spacing: Style.space(2)
            Repeater {
              model: root.tabs
              delegate: Item {
                id: tabItem
                required property var modelData
                required property int index
                width: (parent.width - Style.space(2) * (root.tabs.length - 1)) / root.tabs.length
                height: parent.height
                Rectangle {
                  anchors.fill: parent
                  radius: root.cardRadius
                  color: root.activeTab === tabItem.index ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.14)
                    : tabMouse.containsMouse ? root.rowHot : "transparent"
                  border.width: root.activeTab === tabItem.index ? 1 : 0
                  border.color: Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.55)
                  Behavior on color { ColorAnimation { duration: Style.duration(120) } }
                }
                Rectangle {
                  visible: root.activeTab === tabItem.index
                  anchors.bottom: parent.bottom
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: parent.width - Style.space(16)
                  height: Style.space(2)
                  color: root.blue
                }
                Text {
                  anchors.centerIn: parent
                  text: tabItem.modelData.glyph
                  color: root.activeTab === tabItem.index ? root.blue : tabMouse.containsMouse ? root.ink : root.dim
                  font.family: Style.font.family
                  font.pixelSize: Style.font.subtitle
                }
                MouseArea {
                  id: tabMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.selectTab(tabItem.index)
                }
              }
            }
          }
        }

        // drill-down header
        Row {
          visible: root.activeModule !== ""
          width: parent.width
          height: Style.space(26)
          spacing: Style.space(8)
          Item {
            width: Style.space(24)
            height: Style.space(24)
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
              anchors.fill: parent
              radius: root.cardRadius
              color: backMouse.containsMouse ? root.rowHot : root.cardFill
              border.width: 1
              border.color: backMouse.containsMouse ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.26) : root.cardBorder
            }
            Text {
              anchors.centerIn: parent
              text: "‹"
              color: root.dim
              font.family: root.uiFont
              font.pixelSize: Style.font.heading
            }
            MouseArea {
              id: backMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.closeModule()
            }
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Style.space(32)
            text: root.activeModule === "settings" ? "Settings" : root.moduleName(root.activeModule)
            color: root.ink
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }
        }

        TextField {
          id: commandField
          visible: root.activeModule === "command-bar"
          width: parent.width
          height: Style.space(30)
          placeholderText: "Search modules, windows, processes"
          font.family: root.uiFont
          font.pixelSize: Style.font.body
          text: root.query
          onTextChanged: if (root.activeModule === "command-bar" && text !== root.query) root.search(text)
          onAccepted: if (root.rows().length > 0) root.activateRow(root.rows()[0])
        }

        TextField {
          id: screenField
          visible: root.activeModule === "screentime" && root.screenInputMode !== ""
          width: parent.width
          height: Style.space(30)
          placeholderText: root.screenInputMode === "ignore" ? "App name to ignore" : "Alias from=to, for example zen=browser"
          font.family: root.uiFont
          font.pixelSize: Style.font.body
          text: root.screenInput
          onTextChanged: if (visible && text !== root.screenInput) root.screenInput = text
          onAccepted: root.submitScreenInput()
          onVisibleChanged: {
            if (visible) { text = root.screenInput; forceActiveFocus() }
            else text = ""
          }
          Keys.onEscapePressed: {
            root.screenInputMode = ""
            root.screenInput = ""
            text = ""
          }
        }

        // ---- System ----
        Rectangle {
          visible: root.activeTab === 0 && root.activeModule === ""
          width: parent.width
          height: systemColumn.implicitHeight + Style.space(22)
          radius: root.cardRadius
          color: root.cardFill
          border.width: 1
          border.color: root.cardBorder

          Column {
            id: systemColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.space(11)
            spacing: Style.space(9)

            SectionLabel {
              visible: warningRepeater.count > 0
              label: "WARNINGS"
            }
            ScrollList {
              id: warningScroll
              visible: warningRepeater.count > 0
              maxHeight: Style.space(130)
              body: warningColumn

              Connections {
                target: root
                function onSelectedIndexChanged() {
                  if (root.activeModule === "" && root.activeTab === 0)
                    root.revealRow(warningScroll, warningRepeater.itemAt(root.selectedIndex))
                }
              }
              Column {
                id: warningColumn
                width: warningScroll.width - Style.space(8)
                spacing: Style.space(4)
                Repeater {
                  id: warningRepeater
                  model: root.warningRows()
                  delegate: RowCard {
                    row: modelData
                    rowIndex: index
                  }
                }
              }
            }

            SectionLabel { label: "SUMMARY" }
            Row {
              width: parent.width
              spacing: Style.space(6)
              StatTile {
                width: (parent.width - Style.space(12)) / 3
                label: "Temp"
                glyph: "󰈸"
                value: root.metrics.temperature && root.metrics.temperature.current !== null ? Math.round(root.metrics.temperature.current) + " °C" : "—"
              }
              StatTile {
                width: (parent.width - Style.space(12)) / 3
                label: "Memory"
                glyph: "󰘚"
                value: root.pct(root.metrics.memory ? root.metrics.memory.percent : null)
              }
              StatTile {
                width: (parent.width - Style.space(12)) / 3
                label: "Disk"
                glyph: "󰋊"
                value: root.pct(root.metrics.disk ? root.metrics.disk.percent : null)
              }
            }

            Rectangle { width: parent.width; height: 1; color: root.cardBorder }

            SectionLabel { label: "HARDWARE USAGE" }
            UsageRow {
              glyph: "󰓅"
              title: "CPU"
              percent: Number(root.metrics.cpu_percent || 0)
              detail: root.pct(root.metrics.cpu_percent)
              spark: root.cpuHistory
            }
            UsageRow {
              glyph: "󰘚"
              title: "Memory"
              percent: root.metrics.memory ? Number(root.metrics.memory.percent || 0) : 0
              detail: root.metrics.memory
                ? root.fmtBytes(Number(root.metrics.memory.used_kb || 0) * 1024) + " / " + root.fmtBytes(Number(root.metrics.memory.total_kb || 0) * 1024)
                : "—"
              spark: root.memHistory
            }
            UsageRow {
              glyph: "󰋊"
              title: "Disk"
              percent: root.metrics.disk ? Number(root.metrics.disk.percent || 0) : 0
              detail: root.metrics.disk
                ? root.fmtBytes(root.metrics.disk.used) + " / " + root.fmtBytes(root.metrics.disk.total)
                : "—"
            }
            UsageRow {
              visible: root.gpuPercent() !== null
              glyph: "󰢮"
              title: "GPU"
              percent: root.gpuPercent() === null ? 0 : root.gpuPercent()
              detail: root.gpuPercent() === null ? "—" : Math.round(root.gpuPercent()) + "% busy"
            }

            Rectangle { visible: root.batteryPresent(); width: parent.width; height: 1; color: root.cardBorder }

            Row {
              visible: root.batteryPresent()
              width: parent.width
              spacing: Style.space(6)
              StatTile {
                width: (parent.width - Style.space(6)) / 2
                label: "Battery"
                glyph: "󰁹"
                value: root.pct(root.metrics.battery ? root.metrics.battery.percent : null)
              }
              StatTile {
                width: (parent.width - Style.space(6)) / 2
                label: "Power"
                glyph: "󰚥"
                value: root.batteryPower()
              }
            }

            Rectangle { width: parent.width; height: 1; color: root.cardBorder }

            Row {
              width: parent.width
              spacing: Style.space(8)
              Text {
                text: "󰅐"
                color: root.dim
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                text: root.uptimeText(root.metrics.uptime)
                color: root.dim
                font.family: root.uiFont
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }
        }

        Loader {
          id: doctorSummary
          visible: root.activeTab === 0 && root.activeModule === ""
          width: parent.width
          source: Qt.resolvedUrl("DoctorSummary.qml")
          height: item ? item.implicitHeight : 0
          onLoaded: if (item) item.panel = root
        }

        // ---- Network / Processes / Audio / Display / Utilities ----
        Column {
          visible: root.activeModule === "" && root.activeTab !== 0 && root.activeTab !== 5
          width: parent.width
          spacing: Style.space(6)

          // Sits above the list so it stays in view while the network list
          // scrolls, and it is not rebuilt by the data refresh.
          Rectangle {
            visible: root.wifiPrompt !== ""
            width: parent.width
            height: Style.space(46)
            radius: root.cardRadius
            color: root.cardFill
            border.width: 1
            border.color: root.cardBorder
            TextField {
              id: wifiField
              visible: root.wifiPrompt !== ""
              anchors.fill: parent
              anchors.leftMargin: Style.space(11)
              anchors.rightMargin: Style.space(11)
              placeholderText: "Password for " + root.wifiPrompt
              placeholderTextColor: root.dim
              echoMode: TextInput.Password
              color: root.ink
              font.family: root.uiFont
              font.pixelSize: Style.font.body
              background: Rectangle { color: "transparent" }
              focus: visible
              onVisibleChanged: {
                if (visible) { text = ""; Qt.callLater(forceActiveFocus) }
                else keys.forceActiveFocus()
              }
              // The panel opens with the prompt already up when a network was
              // picked from a closed panel; onVisibleChanged never fires then,
              // and KeyboardPanel hands focus to its content. Claim it back
              // once the window is open.
              Timer {
                interval: 250
                repeat: false
                running: root.opened && root.wifiPrompt !== ""
                onTriggered: wifiField.forceActiveFocus()
              }
              // Empty submit is valid: open or saved networks connect as-is.
              onAccepted: root.connectWifi(root.wifiPrompt, text)
              Keys.onEscapePressed: root.closeWifiPrompt()
            }
          }
          ScrollList {
            id: listScroll
            body: listColumn

            // PanelKeyCatcher owns Up/Down, so the cursor can walk past the
            // fold unless the scroll follows it.
            Connections {
              target: root
              function onSelectedIndexChanged() { listScroll.reveal() }
              function onActiveTabChanged() { listScroll.contentY = 0 }
            }
            function reveal() {
              var rowH = Style.space(58)
              var y = root.selectedIndex * rowH
              if (y < contentY) contentY = y
              else if (y + rowH > contentY + height)
                contentY = Math.max(0, Math.min(contentHeight - height, y + rowH - height))
            }

            Column {
              id: listColumn
              width: parent.width
              spacing: Style.space(4)
              Repeater {
                model: root.rows()
                delegate: RowCard {
                  row: modelData
                  rowIndex: index
                }
              }
            }
          }
        }

        // ---- Controls: category headers with counts ----
        // The controls list is long enough to run past the card, so it needs
        // the same scroll area as the other tabs.
        ScrollList {
          id: controlScroll
          visible: root.activeModule === "" && root.activeTab === 5
          body: controlColumn

          Column {
            id: controlColumn
            width: parent.width
            spacing: Style.space(8)

            Repeater {
              model: root.controlGroups
              delegate: Column {
                id: groupColumn
                required property var modelData
                required property int index
                width: parent.width
                spacing: Style.space(4)

                property int startIndex: {
                  var n = 0
                  for (var i = 0; i < groupColumn.index; i++) n += root.controlGroups[i].ids.length
                  return n
                }
                property int enabledCount: {
                  var n = 0
                  for (var i = 0; i < groupColumn.modelData.ids.length; i++)
                    if (root.moduleEnabled(groupColumn.modelData.ids[i])) n++
                  return n
                }
                property bool isCollapsed: root.collapsedGroups[groupColumn.modelData.title] === true

                Row {
                  id: groupHeader
                  width: parent.width
                  height: Style.space(16)
                  spacing: Style.space(6)
                  TapHandler { onTapped: root.toggleGroup(groupColumn.modelData.title) }
                  HoverHandler { cursorShape: Qt.PointingHandCursor }
                  Text {
                    text: "›"
                    color: root.faint
                    font.family: root.uiFont
                    font.pixelSize: Style.font.caption
                    rotation: groupColumn.isCollapsed ? 0 : 90
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Rectangle {
                    width: Style.space(2)
                    height: Style.space(10)
                    radius: 1
                    color: root.blue
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Text {
                    text: groupColumn.modelData.title
                    color: root.dim
                    font.family: root.uiFont
                    font.pixelSize: Style.font.caption
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.8
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Item { width: parent.width - Style.space(78) - countText.width; height: 1 }
                  Text {
                    id: countText
                    text: groupColumn.enabledCount + "/" + groupColumn.modelData.ids.length
                    color: groupColumn.enabledCount > 0 ? root.blue : root.dim
                    font.family: root.uiFont
                    font.pixelSize: Style.font.caption
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                Column {
                  width: parent.width
                  spacing: Style.space(4)
                  visible: !groupColumn.isCollapsed

                  Repeater {
                    model: groupColumn.modelData.ids
                    delegate: RowCard {
                      required property var modelData
                      required property int index
                      row: ({
                        glyph: root.glyphFor(modelData),
                        title: root.moduleName(modelData),
                        caption: root.moduleCaption(modelData),
                        kind: "switch",
                        checked: root.moduleEnabled(modelData),
                        module: modelData
                      })
                      rowIndex: groupColumn.startIndex + index
                    }
                  }
                }
              }
            }
          }

        }
        // ---- drill-down ----
        Column {
          visible: root.activeModule !== ""
          width: parent.width
          spacing: Style.space(6)
          Text {
            visible: root.activeModule === "settings" && root.warningNotice !== ""
            width: parent.width
            text: root.warningNotice
            color: root.ink
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
          }
          Text {
            visible: (root.activeModule === "startup" || root.activeModule === "plugins" || root.activeModule === "screentime") && root.moduleNotice !== ""
            width: parent.width
            text: root.moduleNotice
            color: Commons.Color.urgent
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
          }
          TextField {
            id: filterField
            visible: root.activeModule === "startup" || root.activeModule === "plugins"
            width: parent.width
            height: Style.space(30)
            placeholderText: root.activeModule === "plugins" ? "Search plugins" : "Search startup applications"
            font.family: root.uiFont
            font.pixelSize: Style.font.body
            text: root.filterText
            onTextChanged: if (visible && text !== root.filterText) {
              root.filterText = text
              root.pendingRemove = ""
              root.selectedIndex = 0
              root.keyboardCursor = false
            }
            onVisibleChanged: {
              if (visible) {
                root.filterText = ""
                text = ""
                forceActiveFocus()
              } else {
                text = ""
              }
            }
            Keys.onUpPressed: root.moveSelection(-1)
            Keys.onDownPressed: root.moveSelection(1)
            Keys.onReturnPressed: if (root.rows().length > 0) root.activateSelection()
            Keys.onEnterPressed: if (root.rows().length > 0) root.activateSelection()
            Keys.onEscapePressed: {
              if (root.filterText !== "") {
                root.filterText = ""
                text = ""
              } else {
                root.closeModule()
              }
            }
          }
          Column {
            visible: root.activeModule === "settings" && root.editedWarning !== null
            width: parent.width
            spacing: Style.space(6)
            Text {
              text: root.editedWarning ? root.editedWarning.label + " threshold (" + root.editedWarning.unit + ")" : ""
              color: root.ink
              font.family: root.uiFont
              font.pixelSize: Style.font.body
            }
            Row {
              width: parent.width
              spacing: Style.space(6)
              TextField {
                id: thresholdField
                width: parent.width - thresholdSave.width - parent.spacing
                readonly property var rule: root.editedWarning
                readonly property var savedValue: rule ? root.stateData.thresholds[root.thresholdKind] : ""
                text: String(savedValue)
                Accessible.name: root.editedWarning ? root.editedWarning.label + " threshold" : ""
                validator: DoubleValidator {
                  bottom: 0
                  top: root.editedWarning ? root.editedWarning.maximum : 100
                  notation: DoubleValidator.StandardNotation
                  locale: "C"
                }
                onRuleChanged: if (rule) {
                  text = String(root.stateData.thresholds[root.thresholdKind])
                  if (activeFocus) selectAll()
                }
                onVisibleChanged: {
                  if (visible) {
                    forceActiveFocus()
                    selectAll()
                  } else {
                    keys.forceActiveFocus()
                  }
                }
                onAccepted: if (thresholdSave.enabled) thresholdSave.clicked()
                Keys.onEscapePressed: root.thresholdKind = ""
              }
              ScratchButton {
                id: thresholdSave
                width: Style.space(58)
                height: Style.space(30)
                label: "Save"
                primary: true
                enabled: root.editedWarning !== null && !alertProc.running
                  && thresholdField.acceptableInput && Number(thresholdField.text) !== thresholdField.savedValue
                onClicked: root.saveWarningSetting("thresholds", root.thresholdKind, thresholdField.text)
              }
            }
          }
          Column {
            id: scratchpadBox
            property bool syncing: false
            property bool saving: false
            readonly property bool focused: scratchpadField.activeFocus
            readonly property bool busy: scratchpadSaveTimer.running || saving
            visible: root.activeModule === "shelf"
            width: parent.width
            spacing: Style.space(6)

            function syncFromPanel() {
              if (root.activeModule !== "shelf") return
              var m = root.moduleData || ({})
              if (m.scratchpad === undefined || m.scratchpad === null) return
              var saved = String(m.scratchpad)
              if (scratchpadField.text === saved) {
                if (!scratchpadSaveTimer.running) scratchpadBox.saving = false
                return
              }
              if (scratchpadField.activeFocus || scratchpadSaveTimer.running || actionProc.running) return
              scratchpadBox.syncing = true
              scratchpadField.text = saved
              scratchpadBox.syncing = false
              scratchpadBox.saving = false
            }
            function scheduleSave() {
              if (scratchpadBox.syncing) return
              scratchpadBox.saving = true
              scratchpadSaveTimer.restart()
            }
            function pasteClipboard() {
              if (clipboardReadProc.running) return
              clipboardReadProc.running = true
            }
            Process {
              id: clipboardReadProc
              command: ["wl-paste", "--no-newline"]
              stdout: StdioCollector {
                onStreamFinished: {
                  var clip = String(text || "")
                  if (clip === "") return
                  scratchpadField.insert(scratchpadField.cursorPosition, clip)
                  scratchpadField.forceActiveFocus()
                }
              }
            }
            Timer {
              id: scratchpadSaveTimer
              interval: 400
              onTriggered: {
                if (actionProc.running) { restart(); return }
                root.runAction("scratchpad-save", scratchpadField.text)
              }
            }
            Item {
              width: parent.width
              height: Style.space(16)
              Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)
                Rectangle {
                  width: Style.space(2)
                  height: Style.space(10)
                  radius: 1
                  color: root.blue
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  text: "SCRATCHPAD"
                  color: root.dim
                  font.family: root.uiFont
                  font.pixelSize: Style.font.caption
                  font.weight: Font.DemiBold
                  font.letterSpacing: 0.8
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
              Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(5)
                visible: scratchpadField.text !== ""
                Rectangle {
                  width: Style.space(5)
                  height: Style.space(5)
                  radius: width / 2
                  color: scratchpadBox.busy ? root.faint : root.blue
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  text: scratchpadBox.busy ? "SAVING" : "SAVED"
                  color: scratchpadBox.busy ? root.faint : root.dim
                  font.family: root.uiFont
                  font.pixelSize: Style.font.caption
                  font.weight: Font.DemiBold
                  font.letterSpacing: 0.6
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }
            Rectangle {
              id: scratchpadCard
              width: parent.width
              radius: root.cardRadius
              color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.04)
              border.width: 1
              border.color: scratchpadBox.focused ? root.blue : root.cardBorder
              Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }
              implicitHeight: scratchpadColumn.implicitHeight
              Column {
                id: scratchpadColumn
                width: parent.width
                spacing: 0
                Item {
                  width: parent.width
                  height: Style.space(108)
                  ScrollView {
                    id: scratchpadScroll
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(11)
                    anchors.rightMargin: Style.space(9)
                    anchors.topMargin: Style.space(10)
                    anchors.bottomMargin: Style.space(6)
                    clip: true
                    ScrollBar.vertical: ScrollBar {
                      policy: ScrollBar.AsNeeded
                      width: Style.space(3)
                      contentItem: Rectangle {
                        implicitWidth: Style.space(3)
                        radius: width / 2
                        color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.24)
                      }
                    }
                    TextArea {
                      id: scratchpadField
                      width: scratchpadScroll.availableWidth
                      placeholderText: "Type or paste your notes…"
                      placeholderTextColor: root.faint
                      wrapMode: TextEdit.Wrap
                      color: root.ink
                      selectionColor: Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.38)
                      selectedTextColor: Commons.Color.background
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                      selectByMouse: true
                      activeFocusOnPress: true
                      background: null
                      padding: 0
                      onTextChanged: scratchpadBox.scheduleSave()
                      Keys.onEscapePressed: keys.forceActiveFocus()
                    }
                  }
                }
                Rectangle {
                  width: parent.width
                  height: 1
                  color: root.cardBorder
                }
                Item {
                  width: parent.width
                  height: Style.space(38)
                  Row {
                    anchors.fill: parent
                    anchors.margins: Style.space(5)
                    spacing: Style.space(5)
                    ScratchButton {
                      width: (parent.width - Style.space(10)) / 3
                      height: parent.height
                      label: "Copy"
                      glyph: "󰅇"
                      primary: true
                      enabled: scratchpadField.text !== ""
                      onClicked: {
                        scratchpadSaveTimer.stop()
                        scratchpadBox.saving = false
                        root.runAction("scratchpad-copy", scratchpadField.text)
                      }
                    }
                    ScratchButton {
                      width: (parent.width - Style.space(10)) / 3
                      height: parent.height
                      label: "Paste"
                      glyph: "󰉉"
                      onClicked: scratchpadBox.pasteClipboard()
                    }
                    ScratchButton {
                      width: (parent.width - Style.space(10)) / 3
                      height: parent.height
                      label: "Clear"
                      glyph: "󰆴"
                      danger: true
                      enabled: scratchpadField.text !== ""
                      onClicked: scratchpadField.text = ""
                    }
                  }
                }
              }
            }
            Connections {
              target: root
              function onModuleDataChanged() { scratchpadBox.syncFromPanel() }
              function onActiveModuleChanged() { scratchpadBox.syncFromPanel() }
            }
          }
          ScrollList {
            id: detailScroll
            maxHeight: Style.space(root.editedWarning ? 315 : 380)
            body: detailColumn

            Connections {
              target: root
              function onSelectedIndexChanged() { Qt.callLater(detailScroll.reveal) }
              function onActiveModuleChanged() { detailScroll.contentY = 0 }
            }
            function reveal() {
              detailColumn.forceLayout()
              root.revealRow(detailScroll, detailRepeater.itemAt(root.selectedIndex))
            }

            Column {
              id: detailColumn
              width: parent.width
              spacing: Style.space(4)
              Repeater {
                id: detailRepeater
                model: root.activeModule === "" ? [] : root.rows()
                delegate: RowCard {
                  row: modelData
                  rowIndex: index
                }
              }
            }
          }
        }

        // ---- footer ----
        Row {
          width: parent.width
          height: Style.space(34)
          spacing: Style.space(8)
          visible: root.activeModule === ""

          Repeater {
            model: [{ label: "Settings", glyph: "⚙", act: "settings" }, { label: "Quit", glyph: "⏻", act: "quit" }]
            delegate: Item {
              id: footDelegate
              required property var modelData
              width: (parent.width - Style.space(8)) / 2
              height: parent.height
              Rectangle {
                anchors.fill: parent
                radius: root.cardRadius
                color: footMouse.containsMouse ? root.rowHot : root.cardFill
                border.width: 1
                border.color: footMouse.containsMouse ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.45) : root.cardBorder
              }
              Row {
                anchors.centerIn: parent
                spacing: Style.space(6)
                Text {
                  text: footDelegate.modelData.glyph
                  color: root.dim
                  font.family: root.uiFont
                  font.pixelSize: Style.font.bodySmall
                }
                Text {
                  text: footDelegate.modelData.label
                  color: root.dim
                  font.family: root.uiFont
                  font.pixelSize: Style.font.bodySmall
                  font.weight: Font.Medium
                }
              }
              MouseArea {
                id: footMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (footDelegate.modelData.act === "quit") root.close()
                  else root.openModule("settings")
                }
              }
            }
          }
        }
      }

      DropArea {
        id: shelfDrop
        anchors.fill: parent
        enabled: root.activeModule === "shelf"
        visible: enabled
        keys: ["text/uri-list", "text/plain"]
        onEntered: function(drag) { drag.accept(Qt.CopyAction) }
        onDropped: function(drop) {
          var added = false
          if (drop.hasUrls) {
            var paths = []
            for (var i = 0; i < drop.urls.length; i++)
              paths.push(root.localShelfPath(String(drop.urls[i])))
            if (paths.length > 0) {
              root.runAction("shelf-add-items", paths)
              added = true
            }
          } else if (drop.hasText) {
            var text = String(drop.text || "")
            if (text.trim() !== "") {
              root.addShelfText(text)
              added = true
            }
          }
          if (added) drop.accept(Qt.CopyAction)
          else drop.accepted = false
        }
      }
    }
  }
}

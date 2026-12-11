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

  // ---------------------------------------------------------------- tokens
  // Vorssaint dark palette: systemBlue accent, white@7.5% cards, white@11%
  // hairlines, secondary text around 60%. Typography is SF Pro upstream, so
  // the panel asks for the proportional UI face instead of the shell's
  // monospace, which made every label read wide and heavy.
  readonly property color blue: "#0a84ff"
  readonly property color ink: Commons.Color.popups.text
  readonly property color dim: Qt.rgba(ink.r, ink.g, ink.b, 0.58)
  readonly property color faint: Qt.rgba(ink.r, ink.g, ink.b, 0.34)
  readonly property color cardFill: Qt.rgba(ink.r, ink.g, ink.b, 0.055)
  readonly property color cardBorder: Qt.rgba(ink.r, ink.g, ink.b, 0.09)
  readonly property color rowHot: Qt.rgba(ink.r, ink.g, ink.b, 0.09)
  readonly property color tileFill: Qt.rgba(ink.r, ink.g, ink.b, 0.05)
  readonly property string uiFont: "sans-serif"
  readonly property int cardRadius: Style.space(12)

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
  readonly property var utilityIds: ["clipboard", "shelf", "command-bar", "pods", "fan", "gpu-boot", "snippets", "cleanup", "ports", "apps", "input", "settings"]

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
  function rowsFor(tab) {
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
    if (root.activeTab === 0) return []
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
    var m = root.moduleData || ({})
    var n = root.metrics.network || m.traffic || ({})
    var wifi = m.wifi || ({})
    var on = wifi.radio === "on"
    var rows = [{ kind: "header", title: "Wi-Fi" }]
    if (root.wifiNotice !== "") rows.push({ glyph: "󰅚", title: root.wifiNotice, kind: "value" })
    if (m.wifiError) {
      rows.push({ glyph: "󰅚", title: String(m.wifiError), caption: "The network CLI did not answer", kind: "value" })
    } else if (!m.wifi) {
      // No radio state yet: show the wait, not a switch in the off position.
      rows.push({ glyph: "󰖩", title: "Wi-Fi", caption: "Reading network state…", kind: "value" })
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
        rows.push({ glyph: "󰑓", title: "Scan for networks", caption: "Refresh the list", kind: "action", act: "wifi-scan" })
        var nets = Array.isArray(m.networks) ? m.networks : []
        for (var w = 0; w < nets.length; w++) {
          var net = nets[w]
          var bands = Array.isArray(net.bands) ? net.bands.join("/") : ""
          rows.push({
            glyph: "󰖩", title: String(net.ssid || "network"),
            caption: [root.wifiSecurity(net), net.signal + "%", bands ? bands + " GHz" : ""].filter(Boolean).join(" · "),
            kind: net.connected === true ? "value" : "select",
            checked: net.connected === true,
            act: net.connected === true ? "" : "wifi-connect", arg: String(net.ssid || "")
          })
        }
        if (nets.length === 0)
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
  function wifiSecurity(net) {
    var value = String((net && net.security) || "").trim()
    return value === "" || value === "--" ? "Open" : value
  }
  function wifiIsOpen(net) {
    var value = String((net && net.security) || "").trim().toLowerCase()
    return value === "" || value === "--" || value === "open" || value === "none"
  }
  // A saved profile reconnects without a prompt; an open network needs no
  // secret at all; anything else asks for the passphrase first.
  function askWifi(ssid) {
    var nets = Array.isArray((root.moduleData || {}).networks) ? root.moduleData.networks : []
    var target = null
    for (var i = 0; i < nets.length; i++) if (nets[i].ssid === ssid) target = nets[i]
    if (target && (target.known === true || root.wifiIsOpen(target))) root.connectWifi(ssid, "")
    else root.wifiPrompt = ssid
  }
  function connectWifi(ssid, secret) {
    if (wifiProc.running) return
    var dev = ((root.moduleData || {}).wifi || {}).device || ""
    var args = ["connect", ssid]
    if (dev !== "") args.push("--interface", dev)
    if (secret !== "") args.push("--password-stdin")
    root.runWifi(args, secret, "connect", ssid)
  }
  function runWifi(args, secret, action, ssid) {
    if (wifiProc.running) return
    root.wifiNotice = action === "connect" ? "Connecting to " + ssid + "…" : ""
    wifiProc.pendingAction = action
    wifiProc.pendingSsid = ssid || ""
    wifiProc.secret = secret || ""
    wifiProc.sendSecret = (secret || "") !== ""
    wifiProc.command = ["omarchy-network-wifi"].concat(args)
    wifiProc.running = true
  }
  function cycleWifiBand() {
    var wifi = (root.moduleData || {}).wifi || ({})
    var order = ["auto"]
    if (Array.isArray(wifi.band_available)) order = order.concat(wifi.band_available)
    var current = wifi.band_selected || "auto"
    var next = order[(Math.max(0, order.indexOf(current)) + 1) % order.length]
    root.runWifi(["band", next], "", "band", "")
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

  function detailRows() {
    var m = root.moduleData || ({})
    var rows = []
    if (root.activeModule === "settings") {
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
      rows.push({ glyph: "󰁁", title: "Export settings", caption: "Writes settings-export.json", kind: "action", act: "settings-export", chevron: true })
      return rows
    }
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
      rows.push({ kind: "header", title: "Shelf" })
      if (items.length === 0) rows.push({ glyph: "󰉉", title: "Shelf is empty", kind: "value" })
      for (var s = 0; s < Math.min(items.length, 8); s++)
        rows.push({ glyph: "󰉉", title: String(items[s]).replace(/\s+/g, " ").slice(0, 46), caption: "Shelf item", kind: "button", actionText: "Remove", act: "shelf-remove", arg: String(s) })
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
  function refresh() {
    stateProc.running = true
    metricsProc.running = true
    refreshTab()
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
    root.dataRequest = id
    dataProc.command = ["/usr/bin/python3", root.corePath, "data", id]
    dataProc.running = true
  }
  function openModule(id) {
    root.activeModule = id
    root.selectedIndex = 0
    root.query = ""
    root.moduleData = ({})
    if (id !== "gpu-boot") root.loadModule(id)
  }
  function closeModule() {
    root.activeModule = ""
    root.selectedIndex = 0
    root.dataRequest = ""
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
  function runAction(name, arg, arg2) {
    var command = ["/usr/bin/python3", root.corePath, "action", name]
    if (arg !== undefined && arg !== null && String(arg) !== "") command.push(String(arg))
    if (arg2 !== undefined && arg2 !== null && String(arg2) !== "") command.push(String(arg2))
    actionProc.command = command
    actionProc.running = true
  }
  function selectTab(index) {
    root.activeTab = Math.max(0, Math.min(root.tabs.length - 1, index))
    root.activeModule = ""
    root.selectedIndex = 0
    root.keyboardCursor = false
    root.dataRequest = ""
    root.moduleData = ({})
    root.refreshTab()
  }
  function activateRow(row) {
    if (!row || row.kind === "header") return
    if (row.act === "wifi-radio") root.runWifi([((root.moduleData || {}).wifi || {}).radio === "on" ? "off" : "on"], "", "radio", "")
    else if (row.act === "wifi-scan") root.runWifi(["scan"], "", "scan", "")
    else if (row.act === "wifi-connect") root.askWifi(row.arg)
    else if (row.act === "wifi-band") root.cycleWifiBand()
    else if (row.act === "wifi-disconnect") {
      var wifiDev = ((root.moduleData || {}).wifi || {}).device || ""
      root.runWifi(wifiDev === "" ? ["disconnect"] : ["disconnect", wifiDev], "", "disconnect", "")
    }
    else if (row.act === "open-router") root.runAction("open-router")
    else if (row.kind === "switch") root.toggleModule(row.module)
    else if (row.act === "dns") root.applyDns(row.arg)
    else if (row.act === "identity") root.applyIdentity(row.arg)
    else if (row.act === "bar-metric") root.setBarMetric(row.arg)
    else if (row.module) root.openModule(row.module)
    else if (row.act) root.runAction(row.act, row.arg)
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
          var cpu = root.cpuHistory.slice(-29)
          cpu.push(Number(parsed.cpu_percent || 0))
          root.cpuHistory = cpu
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
        } catch (error) { root.moduleData = ({}) }
      }
    }
  }
  Process { id: toggleProc; onExited: root.refresh() }
  Process { id: actionProc; onExited: root.refreshModule() }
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
  // Wi-Fi connect/disconnect/radio/scan/band through Omarchy's own CLI. The
  // passphrase goes over stdin so it never shows up in the process list.
  Process {
    id: wifiProc
    stdinEnabled: true
    property string pendingAction: ""
    property string pendingSsid: ""
    property string secret: ""
    property bool sendSecret: false
    stderr: StdioCollector { id: wifiErr; waitForEnd: true }
    onStarted: {
      if (sendSecret) write(secret + "\n")
      secret = ""
      sendSecret = false
    }
    onExited: function(code) {
      var err = String(wifiErr.text || "").trim()
      var action = wifiProc.pendingAction
      var ssid = wifiProc.pendingSsid
      wifiProc.pendingAction = ""
      wifiProc.pendingSsid = ""
      if (code === 0) {
        root.wifiNotice = ""
        if (action === "connect") root.wifiPrompt = ""
      } else if (action === "connect" && /secrets were required|password/i.test(err)) {
        root.wifiPrompt = ssid
        root.wifiNotice = "Password needed for " + ssid
      } else {
        root.wifiNotice = err === "" ? "Wi-Fi change failed" : err.split("\n").pop()
      }
      root.reloadNetworkIfVisible()
    }
  }
  // The action can outlive the view (a polkit prompt is slow): load the fresh
  // state only if the Network list is still the page on screen.
  function reloadNetworkIfVisible() {
    if (root.activeModule === "" && root.activeTab === 1) root.loadModule("network")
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

  Timer { interval: 3000; repeat: true; running: root.opened; onTriggered: metricsProc.running = true }
  Timer { interval: 5000; repeat: true; running: root.opened && root.activeModule !== ""; onTriggered: root.refreshModule() }
  // Streams start and stop on their own; the mixer tab must follow them, or it
  // shows the list from whenever the tab was opened.
  Timer {
    interval: 3000
    repeat: true
    running: root.opened && root.activeModule === "" && root.tabs[root.activeTab] && root.tabs[root.activeTab].id === "audio"
    onTriggered: if (!dataProc.running) root.loadModule("audio")
  }

  onOpenedChanged: if (root.opened) root.refresh()

  // ---------------------------------------------------------------- widgets
  component VsSwitch: Item {
    id: sw
    property bool checked: false
    width: Style.space(42)
    height: Style.space(24)
    Rectangle {
      id: track
      anchors.fill: parent
      radius: height / 2
      color: sw.checked ? root.blue : Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.18)
      Behavior on color { ColorAnimation { duration: Style.duration(130) } }
      Rectangle {
        width: parent.height - Style.space(4)
        height: width
        radius: width / 2
        y: Style.space(2)
        x: sw.checked ? parent.width - width - Style.space(2) : Style.space(2)
        color: "#ffffff"
        Behavior on x { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }
      }
    }
  }

  component StatTile: Rectangle {
    id: tile
    property string label: ""
    property string glyph: ""
    property string value: ""
    radius: Style.space(9)
    color: root.tileFill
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
      radius: height / 2
      color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.14)
    }
    Rectangle {
      width: Math.max(2, parent.width * Math.max(0, Math.min(1, bar.percent / 100)))
      height: parent.height
      radius: height / 2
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
        width: Style.space(96)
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
      width: Math.max(Style.space(40), parent.width - Style.space(96) - Style.space(96) - Style.space(8))
      values: usage.spark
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
      : (root.keyboardCursor && root.selectedIndex === card.rowIndex) ? Qt.rgba(root.blue.r, root.blue.g, root.blue.b, 0.10)
      : root.cardFill
    border.width: card.row.kind === "header" ? 0 : 1
    border.color: root.cardBorder

    function trigger() {
      if (card.row.kind === "header") return
      if (card.row.act) root.activateRow(card.row)
      else if (card.row.module) root.openModule(card.row.module)
    }

    Text {
      visible: card.row.kind === "header"
      anchors.left: parent.left
      anchors.leftMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      text: String(card.row.title || "").toUpperCase()
      color: root.faint
      font.family: root.uiFont
      font.pixelSize: Style.font.bodySmall
      font.letterSpacing: 0.6
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      enabled: card.row.kind !== "header"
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
          color: root.ink
          font.family: root.uiFont
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          elide: Text.ElideRight
        }
        Text {
          width: parent.width
          visible: (card.row.caption || "") !== ""
          text: card.row.caption || ""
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
        height: body.height
        Row {
          id: tailRow
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)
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
          Text {
            visible: card.row.kind === "button"
            text: card.row.actionText || ""
            color: stopMouse.containsMouse ? root.blue : root.faint
            font.family: root.uiFont
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
            MouseArea {
              id: stopMouse
              anchors.fill: parent
              anchors.margins: -Style.space(6)
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.activateRow(card.row)
            }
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
      // While the password field is up, the panel must not treat typing as
      // navigation, even before focus lands.
      blocked: commandField.activeFocus || root.wifiPrompt !== ""
      onCloseRequested: root.activeModule !== "" ? root.closeModule() : root.close()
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
          height: Style.space(38)
          radius: Style.space(12)
          color: root.cardFill
          border.width: 1
          border.color: root.cardBorder

          Row {
            anchors.fill: parent
            anchors.margins: Style.space(4)
            Repeater {
              model: root.tabs
              delegate: Item {
                id: tabItem
                required property var modelData
                required property int index
                width: parent.width / root.tabs.length
                height: parent.height
                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(8)
                  color: root.activeTab === tabItem.index ? root.blue : "transparent"
                }
                Text {
                  anchors.centerIn: parent
                  text: tabItem.modelData.glyph
                  color: root.activeTab === tabItem.index ? "#ffffff" : root.dim
                  font.family: Style.font.family
                  font.pixelSize: Style.font.subtitle
                }
                MouseArea {
                  anchors.fill: parent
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
              radius: Style.space(7)
              color: backMouse.containsMouse ? root.rowHot : root.cardFill
              border.width: 1
              border.color: root.cardBorder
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

            Text {
              text: "SUMMARY"
              color: root.dim
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
              font.weight: Font.DemiBold
              font.letterSpacing: 0.8
            }
            Row {
              width: parent.width
              spacing: Style.space(6)
              StatTile {
                width: (parent.width - Style.space(12)) / 3
                label: "CPU"
                glyph: "󰓅"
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

            Text {
              text: "HARDWARE USAGE"
              color: root.dim
              font.family: root.uiFont
              font.pixelSize: Style.font.caption
              font.weight: Font.DemiBold
              font.letterSpacing: 0.8
            }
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
          Flickable {
            id: listScroll
            width: parent.width
            height: Math.min(listColumn.implicitHeight, Style.space(380))
            contentWidth: width
            contentHeight: listColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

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
              spacing: Style.space(6)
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
        Column {
          visible: root.activeModule === "" && root.activeTab === 5
          width: parent.width
          spacing: Style.space(8)

          Repeater {
            model: root.controlGroups
            delegate: Column {
              id: groupColumn
              required property var modelData
              required property int index
              width: parent.width
              spacing: Style.space(6)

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
                Text {
                  text: groupColumn.modelData.title
                  color: root.dim
                  font.family: root.uiFont
                  font.pixelSize: Style.font.caption
                  font.weight: Font.DemiBold
                  font.letterSpacing: 0.8
                  anchors.verticalCenter: parent.verticalCenter
                }
                Item { width: parent.width - Style.space(70) - countText.width; height: 1 }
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
                spacing: Style.space(6)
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

        // ---- drill-down ----
        Column {
          visible: root.activeModule !== ""
          width: parent.width
          spacing: Style.space(6)
          Flickable {
            id: detailScroll
            width: parent.width
            height: Math.min(detailColumn.implicitHeight, Style.space(380))
            contentWidth: width
            contentHeight: detailColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Connections {
              target: root
              function onSelectedIndexChanged() { detailScroll.reveal() }
              function onActiveModuleChanged() { detailScroll.contentY = 0 }
            }
            function reveal() {
              var rowH = Style.space(58)
              var y = root.selectedIndex * rowH
              if (y < contentY) contentY = y
              else if (y + rowH > contentY + height)
                contentY = Math.max(0, Math.min(contentHeight - height, y + rowH - height))
            }

            Column {
              id: detailColumn
              width: parent.width
              spacing: Style.space(6)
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
                radius: Style.space(8)
                color: footMouse.containsMouse ? root.rowHot : root.cardFill
                border.width: 1
                border.color: root.cardBorder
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
    }
  }
}

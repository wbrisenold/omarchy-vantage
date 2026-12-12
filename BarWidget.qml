import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Thin bar host; the real control surface lives in Panel.qml.
BarWidget {
  id: root
  moduleName: "ken.vantage"

  readonly property string corePath: Quickshell.env("HOME") + "/.config/omarchy/plugins/ken.vantage/vantage.py"
  property var metrics: ({})
  readonly property bool panelOpen: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  // Free disk space is the default bar reading. Settings can switch it to
  // memory or CPU; the value lives on this bar entry in shell.json.
  readonly property string barMetric: {
    var value = root.settings ? String(root.settings.barMetric || "") : ""
    return value === "memory" ? "memory" : "disk-free"
  }
  function fmtFree(value) {
    var n = Math.max(0, Number(value) || 0)
    var units = ["B", "K", "M", "G", "T"]
    var i = 0
    while (n >= 1024 && i < units.length - 1) { n /= 1024; i++ }
    var text = n.toFixed(1)
    if (text.slice(-2) === ".0") text = text.slice(0, -2)
    return text + units[i]
  }
  function fmtExact(value) {
    var n = Math.max(0, Number(value) || 0)
    var units = ["B", "KB", "MB", "GB", "TB"]
    var i = 0
    while (n >= 1024 && i < units.length - 1) { n /= 1024; i++ }
    return (i === 0 ? Math.round(n) : n.toFixed(n >= 10 ? 1 : 2)) + " " + units[i]
  }
  readonly property string metricText: {
    var metrics = root.metrics || ({})
    if (root.barMetric === "memory") {
      var mem = metrics.memory
      return "󰘚 " + (mem && mem.percent !== null && mem.percent !== undefined ? Math.round(mem.percent) + "%" : "—")
    }
    var disk = metrics.disk
    return "󰋊 " + (disk && disk.free !== undefined && disk.free !== null ? root.fmtFree(disk.free) : "—")
  }
  readonly property string label: {
    var text = root.metricText
    var alerts = root.metrics && root.metrics.alerts && root.metrics.alerts.length > 0
    return (text && text.length ? text : "Vantage") + (alerts ? " 󰀦" : "")
  }
  readonly property string tooltip: {
    var metrics = root.metrics || ({})
    var alerts = metrics.alerts || []
    var prefix = alerts.length > 0 ? alerts.length + (alerts.length === 1 ? " alert · " : " alerts · ") : ""
    if (root.barMetric === "memory") {
      var mem = metrics.memory
      var memText = mem && mem.percent !== null && mem.percent !== undefined
        ? "Memory " + Math.round(mem.percent) + "% used" : "Memory unavailable"
      return "Vantage · " + prefix + memText
    }
    var disk = metrics.disk
    var diskText = disk && disk.free !== undefined && disk.free !== null
      ? "Disk free " + root.fmtExact(disk.free) : "Disk unavailable"
    return "Vantage · " + prefix + diskText
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function refreshMetrics() { metricsProc.running = true }
  function setBarMetric(value) {
    var next = String(value || "")
    if (next !== "memory") next = "disk-free"
    var nextSettings = Object.assign({}, root.settings, { barMetric: next })
    root.settings = nextSettings
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, nextSettings)
  }
  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function togglePanel() { if (panelLoader.item) panelLoader.item.toggle() }
  function openModule(id) { if (panelLoader.item && panelLoader.item.openModule) { panelLoader.item.openModule(id); root.open() } }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  Process {
    id: metricsProc
    command: ["/usr/bin/python3", root.corePath, "metrics"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const parsed = JSON.parse(String(text))
          root.metrics = (parsed && typeof parsed === "object") ? parsed : ({})
        } catch (error) { root.metrics = ({}) }
      }
    }
  }

  // One read at start fills the bar label. After that, Python runs only when
  // the panel opens: the panel reads metrics and hands the same answer back.
  Component.onCompleted: root.refreshMetrics()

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

  ShellIpc {
    target: "ken.vantage"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
    function openModule(id: string): void { root.openModule(id) }
    function refresh(): void {
      root.refreshMetrics()
      if (panelLoader.item && panelLoader.item.refresh) panelLoader.item.refresh(true)
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.label || "Vantage"
    active: !!(root.metrics && root.metrics.alerts && root.metrics.alerts.length > 0)
    tooltipText: root.tooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.close()
      else root.togglePanel()
    }
  }

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()
}

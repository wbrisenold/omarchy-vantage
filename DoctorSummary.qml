import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons

Item {
    id: root
    required property var panel
    implicitHeight: pane.implicitHeight
    property string version: "2.0.0"
    property var rows: []
    property var verdict: ({state: "unknown", count: 0})
    property var fixes: []
    property real lastScan: 0
    property real now: Date.now() / 1000
    property string hostname: "This computer"
    property string notice: ""
    property string busyCheck: ""
    property var openDetails: ({})
    property string agentName: "codex gpt-5.6 reasoning low"
    property bool autoCheck: true
    readonly property bool scanning: collector.running
    readonly property var problems: rows.filter(function(r) { return (r.state === "warn" || r.state === "bad") && !r.dismissed })
    readonly property var others: rows.filter(function(r) { return r.state !== "skipped" && problems.indexOf(r) < 0 })
    readonly property var recentFixes: fixes.filter(function(f) { return f.status === "fixed" }).slice(0, 3)
    readonly property string iconState: rows.length ? verdict.state : "unknown"
    readonly property string headline: !rows.length ? (scanning ? "Checking your computer…" : "Let's check your computer") : verdict.count === 0 ? "All good" : verdict.count === 1 ? "1 thing needs you" : verdict.count + " things need you"
    readonly property color ink: panel.ink
    readonly property color dim: panel.dim
    readonly property color good: "#8fd694"
    readonly property color warning: "#e8b572"
    readonly property color danger: "#ef8a78"
    function tint(state) { return state === "bad" ? danger : state === "warn" ? warning : state === "ok" ? good : dim }
    function ago(ts) { if (!ts) return "not checked yet"; var s = Math.max(0, Math.round(now - ts)); return s < 60 ? "checked just now" : s < 3600 ? "checked " + Math.floor(s / 60) + " min ago" : "checked " + Math.floor(s / 3600) + " h ago" }
    function when(ts) { var s = Math.max(0, Math.round(now - ts)); return s < 3600 ? "just now" : s < 86400 ? "today" : Math.floor(s / 86400) + " days ago" }
    function fixFor(check) { for (var i = 0; i < fixes.length; i++) if (fixes[i].check === check && (fixes[i].status === "working" || fixes[i].status === "not_fixed")) return fixes[i]; return null }
    function args(action, extra) { return ["/usr/bin/env", "DOCTOR_AGENT_COMMAND=codex --model gpt-5.6 --reasoning-effort low", "/usr/bin/python3", Qt.resolvedUrl("doctor/doctor.py").toString().replace(/^file:\/\//, ""), action].concat(extra || []) }
    function scan() { if (!collector.running) { collector.command = args("scan"); collector.running = true } }
    function act(action, check) { if (actor.running) return; busyCheck = check || ""; actor.command = args(action, check ? [check] : []); actor.running = true }
    function fix(check) { act("fix", check) }
    function toggleDetails(id) { var d = {}; for (var k in openDetails) d[k] = openDetails[k]; d[id] = !d[id]; openDetails = d }
    function ingest(line) { var e; try { e = JSON.parse(line) } catch (err) { return }; if (e.type === "state") { rows = e.rows || []; verdict = e.verdict || verdict; fixes = e.fixes || []; lastScan = e.last_scan || lastScan; hostname = e.host || hostname; now = Date.now() / 1000; (e.updates || []).forEach(function(u) { var r = rows.filter(function(x) { return x.id === u.check })[0]; notice = (u.status === "fixed" ? "Fixed! " : "Not fixed yet: ") + (r ? r.title : u.check) }) } else if (e.type === "fix_start") notice = "Codex is working on it. Doctor will check again when it finishes."; else if (e.type === "error") notice = e.message }
    Component.onCompleted: { stateProc.command = args("state"); stateProc.running = true; scan() }
    Timer { interval: 900000; repeat: true; running: true; onTriggered: root.scan() }
    Timer { interval: 15000; repeat: true; running: true; onTriggered: root.now = Date.now() / 1000 }
    Process { id: collector; stdout: SplitParser { onRead: function(line) { root.ingest(line) } } }
    Process { id: actor; stdout: SplitParser { onRead: function(line) { root.ingest(line) } } onExited: root.busyCheck = "" }
    Process { id: stateProc; stdout: SplitParser { onRead: function(line) { root.ingest(line) } } }
    StatusPane { id: pane; width: parent.width; host: root }
}

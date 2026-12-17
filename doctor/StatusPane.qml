import QtQuick
import qs.Commons
import "."

// The whole of Doctor on one screen: the verdict, the problems in plain words
// with one button each, then everything that's fine folded into a single line.
Column {
    id: pane
    required property var host
    width: parent ? parent.width : 0
    spacing: 6

    component Words: Text { font.family: Style.font.family; color: pane.host.ink; wrapMode: Text.WordWrap; textFormat: Text.PlainText }

    Row {
        width: parent.width; height: 34; spacing: 8
        MedicalCross { width: 24; height: 24; state: host.iconState; busy: host.scanning; style: host.iconStyle; ok: host.good; warn: host.warning; bad: host.danger; dim: host.dim; anchors.verticalCenter: parent.verticalCenter }
        Column {
            width: parent.width - 40 - checkButton.width; spacing: 1; anchors.verticalCenter: parent.verticalCenter
            Words { width: parent.width; text: host.headline; font.pixelSize: Style.font.body; color: host.rows.length ? host.tint(host.verdict.count ? host.verdict.state : "ok") : host.ink }
            Words { width: parent.width; text: host.hostname + " · " + (host.scanning ? "checking…" : host.ago(host.lastScan)); font.pixelSize: Style.font.caption; color: host.dim }
        }
        DoctorAction { id: checkButton; implicitHeight: 28; text: host.scanning ? "Checking…" : "Check"; enabled: !host.scanning; ink: host.ink; accent: host.good; anchors.verticalCenter: parent.verticalCenter; onClicked: host.scan() }
    }

    Rectangle {
        width: parent.width; visible: host.notice !== ""; height: visible ? noticeText.implicitHeight + 20 : 0; radius: 8
        color: Qt.alpha(host.ink, 0.06)
        Words { id: noticeText; x: 12; y: 10; width: parent.width - 48; text: host.notice; font.pixelSize: 13 }
        Words { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: "×"; font.pixelSize: 18; color: host.dim }
        MouseArea { anchors.fill: parent; onClicked: host.notice = "" }
    }

    Words {
        width: parent.width; visible: host.rows.length > 0 && host.problems.length === 0
        text: "Nothing needs your attention. Doctor keeps an eye on things in the background."
        font.pixelSize: 14; color: host.dim
    }

    Repeater {
        model: host.problems
        Rectangle {
            id: problem
            required property var modelData
            readonly property var work: host.fixFor(modelData.id)
            readonly property bool busy: host.busyCheck === modelData.id
            width: pane.width; height: body.implicitHeight + 14; radius: host.radius
            color: host.card; border.color: host.edge
            Column {
                id: body; x: 10; y: 7; width: parent.width - 20; spacing: 5
                Row {
                    width: parent.width; spacing: 10
                    Rectangle { width: 7; height: 7; radius: 4; color: host.tint(problem.modelData.state); anchors.verticalCenter: parent.verticalCenter }
                    Words { width: parent.width - 17; text: problem.modelData.title; font.pixelSize: Style.font.bodySmall; elide: Text.ElideRight; maximumLineCount: 1 }
                }
                Words { width: parent.width; text: problem.modelData.advice; font.pixelSize: Style.font.bodySmall; color: host.dim; visible: text !== "" }
                Words {
                    width: parent.width; font.pixelSize: Style.font.caption; color: host.warning
                    visible: text !== ""
                    text: problem.modelData.came_back ? "This came back after you said it was fine, because it got worse."
                        : problem.work && problem.work.status === "working" ? "Your agent is working on this. Doctor checks again when it's done."
                        : problem.work && problem.work.status === "not_fixed" ? "Your agent finished, but Doctor still sees the problem." : ""
                }
                Flow {
                    width: parent.width; spacing: 5
                    DoctorAction {
                        implicitHeight: 28
                        text: problem.busy ? "Working…" : !host.agentName ? "Choose agent" : problem.work ? "Ask again" : "Fix it"
                        primary: true; enabled: !problem.busy; ink: host.ink; accent: host.tint(problem.modelData.state)
                        onClicked: host.fix(problem.modelData.id)
                    }
                    DoctorAction { text: "Check again"; visible: !!problem.work; enabled: !problem.busy; ink: host.ink; accent: host.good; onClicked: host.act("recheck", problem.modelData.id) }
                    DoctorAction { text: "It's fine"; enabled: !problem.busy; ink: host.ink; accent: host.good; onClicked: host.act("fine", problem.modelData.id) }
                    DoctorAction { text: host.openDetails[problem.modelData.id] ? "Hide details" : "Details"; ink: host.ink; accent: host.good; onClicked: host.toggleDetails(problem.modelData.id) }
                }
                Column {
                    width: parent.width; spacing: 6; visible: !!host.openDetails[problem.modelData.id]
                    Words { width: parent.width; text: problem.modelData.details; font.pixelSize: 12; color: host.dim; visible: text !== "" }
                    Words { width: parent.width; text: problem.modelData.command ? "To look yourself: " + problem.modelData.command : ""; font.pixelSize: 12; font.family: "monospace"; color: host.dim; visible: text !== "" }
                }
            }
        }
    }

    Words {
        width: parent.width; visible: host.recentFixes.length > 0; font.pixelSize: 12; color: host.dim
        text: "Recently fixed: " + host.recentFixes.map(function(f) {
            var r = host.rows.filter(function(x) { return x.id === f.check })[0]
            return (r ? r.name : f.check) + " · " + host.when(f.resolved)
        }).join("   ")
    }

    Item {
        width: parent.width; height: about.implicitHeight
        Words { text: "Doctor " + host.version; font.pixelSize: 11; color: host.dim; anchors.verticalCenter: parent.verticalCenter }
        DoctorAction {
            id: about
            anchors.right: parent.right
            text: "⚙"
            implicitWidth: 30
            implicitHeight: 28
            fitCaption: true
            ink: host.ink
            accent: host.good
            onClicked: host.page = "about"
        }
    }
}

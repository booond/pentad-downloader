pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.components
import qs.theme
import "logic/jobs.mjs" as Jobs

// The Download tool in the left menu: paste or drop links, pick video or sound, press Download. The
// queue under it shows each link's progress, then opens the file or its folder. The work runs in the
// controller (Controller.qml), so it goes on when the menu closes.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller

    readonly property string toolId: "maxxxbond.downloader"
    property bool canAppendInput: true
    property string mode: "auto"
    property string message: ""
    readonly property bool preview: services.preview || (!!context && context.preview === true)
    readonly property var jobs: controller ? controller.state.jobs : []
    property var jobIds: []
    function syncJobIds() {
        const next = Jobs.rowIds(jobIds, jobs)
        if (next !== jobIds) jobIds = next
    }
    onJobsChanged: syncJobIds()
    Component.onCompleted: syncJobIds()
    readonly property var summary: controller ? controller.summary : ({ active: 0, percent: null, finished: false })

    function t(source, args) { return services.text(source, args) }
    function icon(name) { return Qt.resolvedUrl("icons/" + name + ".svg") }
    function fileUrl(path) { return "file://" + String(path).split("/").map(encodeURIComponent).join("/") }

    function acceptInput(items, choice) {
        if (!Array.isArray(items) || !items.length) return false
        if (["", "replace", "append"].indexOf(choice) < 0) return false
        if (links.text.trim() && !choice) return false
        const incoming = items.map(item => item && (typeof item.value === "string" ? item.value : item.uri || "")).join("\n")
        if (!Jobs.linksIn(incoming, 1).length) return false
        const next = choice === "append" && links.text.trim() ? links.text.trim() + "\n" + incoming : incoming
        if (next.length > Jobs.MAX_INPUT) return false
        links.text = next
        message = ""
        return true
    }

    function paste() {
        clipboard.text = ""
        clipboard.paste()
        const raw = clipboard.text
        clipboard.text = ""
        if (raw.length > Jobs.MAX_INPUT) {
            message = t("Too much text. Paste a smaller batch.")
            return false
        }
        const found = Jobs.linksIn(raw, Jobs.MAX_LINKS + 1)
        if (!found.length) {
            message = t("The clipboard has no link.")
            return false
        }
        const next = links.text.trim() ? links.text.trim() + "\n" + found.join("\n") : found.join("\n")
        if (next.length > Jobs.MAX_INPUT) {
            message = t("Too much text. Paste a smaller batch.")
            return false
        }
        if (Jobs.linksIn(next, Jobs.MAX_LINKS + 1).length > Jobs.MAX_LINKS) {
            message = t("Add up to {count} links at a time.", {count: Jobs.MAX_LINKS})
            return false
        }
        links.text = next
        message = ""
        return true
    }

    function start() {
        if (preview || !controller) return
        if (links.text.length > Jobs.MAX_INPUT) {
            message = t("Too much text. Paste a smaller batch.")
            return
        }
        if (!Jobs.linksIn(links.text, 1).length && !paste()) return
        const result = controller.add(links.text, mode)
        if (result.added > 0) {
            links.text = ""
            message = ""
        } else if (result.reason === "full") {
            message = t("Download queue is full. Try again when jobs finish.")
        } else if (result.reason === "too-many") {
            message = t("Add up to {count} links at a time.", {count: Jobs.MAX_LINKS})
        } else if (result.reason === "too-large") {
            message = t("Too much text. Paste a smaller batch.")
        } else {
            message = services.safeMode ? t("Downloads are off in safe mode.") : t("These links are already downloading.")
        }
    }

    function retryJob(id) {
        if (preview || !controller) return
        if (controller.retry(id)) message = ""
        else message = services.safeMode ? t("Downloads are off in safe mode.") : t("Download queue is full. Try again when jobs finish.")
    }

    function openFolder() {
        const done = root.jobs.find(job => job.status === "done" && job.folder)
        if (done) {
            Qt.openUrlExternally(fileUrl(done.folder))
            return
        }
        const home = String(Quickshell.env("HOME") || "")
        const configured = String(settings.folder || "").trim().replace(/^~(?=\/|$)/, home)
        Qt.openUrlExternally(fileUrl(configured || home + "/Downloads"))
    }

    implicitWidth: 330
    implicitHeight: content.implicitHeight

    TextEdit {
        id: clipboard
        visible: false
    }

    Column {
        id: content
        width: root.width
        spacing: Metrics.space3

        PentadTextArea {
            id: links
            objectName: "downloader-links"
            width: parent.width
            placeholderText: root.t("Links to download: video, music, pictures, files")
            Component.onCompleted: text = root.services.toolWorkspace.draftFor(root.toolId)
            onTextChanged: root.services.toolWorkspace.setDraft(root.toolId, text)
        }

        PentadSegmented {
            objectName: "downloader-mode"
            width: parent.width
            fill: Theme.tokens.surfaceRaised
            accessibleName: root.t("What to save")
            options: [
                { value: "auto", label: root.t("Everything"), icon: root.icon("videocam"), description: root.t("Video, pictures or the file, whatever the link has") },
                { value: "audio", label: root.t("Sound only"), icon: root.icon("music-note"), description: root.t("The sound as an MP3") }
            ]
            value: root.mode
            onActivated: function (value) { root.mode = value }
        }

        PentadText {
            objectName: "downloader-message"
            visible: root.message !== ""
            width: parent.width
            text: root.message
            textFormat: Text.PlainText
            role: "caption"
            color: Theme.tokens.error
            wrapMode: Text.Wrap
        }

        PentadActionBar {
            objectName: "downloader-actions"
            width: parent.width
            primaryText: root.t("Download", { context: "button" })
            primaryEnabled: !root.preview && !!root.controller
            actions: [
                { id: "paste", symbol: "phone/content-paste-go", name: root.t("Paste link") },
                { id: "folder", symbol: "tools/folder-open", name: root.t("Open the download folder") }
            ]
            onPrimaryClicked: root.start()
            onActivated: function (id) {
                if (id === "paste") root.paste()
                else if (id === "folder") root.openFolder()
            }
        }

        // The queue: newest first.
        Column {
            width: parent.width
            visible: root.jobs.length > 0
            spacing: 0

            Item {
                width: parent.width
                implicitHeight: Metrics.controlSmall
                PentadText {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.summary.active > 0
                        ? root.services.plural(root.summary.active, "{count} downloading", "{count} downloading")
                        : root.t("Downloads")
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
                PentadButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.summary.finished
                    variant: "quiet"
                    controlHeight: Metrics.controlSmall
                    text: root.t("Clear")
                    accessibleName: root.t("Clear finished downloads")
                    onClicked: if (root.controller) root.controller.clearFinished()
                }
            }

            Repeater {
                model: root.jobIds
                delegate: PentadListRow {
                    id: row
                    required property string modelData
                    required property int index
                    // A removed delegate can outlive a structural model change by a frame.
                    // Never bind it to a different job just because its index was reused.
                    readonly property var job: root.jobs[index] && root.jobs[index].id === modelData
                        ? root.jobs[index] : root.jobs.find(item => item.id === modelData) || null
                    readonly property var shown: job ? Jobs.describe(job, (source, args) => root.services.text(source, args),
                        (count, one, other, args) => root.services.plural(count, one, other, args)) : ({ title: "", subtitle: "", icon: "", tone: "muted" })
                    readonly property bool running: !!job && job.status === "running"
                    readonly property bool waiting: !!job && job.status === "queued"
                    readonly property bool done: !!job && job.status === "done"
                    readonly property bool failed: !!job && (job.status === "failed" || job.status === "cancelled")
                    visible: !!job
                    width: parent.width
                    leftPadding: 0
                    rightPadding: 0
                    iconSource: root.icon(shown.icon)
                    iconColor: shown.tone === "error" ? Theme.tokens.error : shown.tone === "done" ? Theme.tokens.accent : Theme.tokens.textMuted
                    title: shown.title
                    subtitle: shown.subtitle
                    onActivated: {
                        if (done && job.files.length === 1) Qt.openUrlExternally(root.fileUrl(job.files[0]))
                        else if (done && job.folder) Qt.openUrlExternally(root.fileUrl(job.folder))
                        else if (failed && root.controller) root.retryJob(modelData)
                    }

                    PentadProgressRing {
                        visible: row.running
                        width: Metrics.statusIcon
                        height: Metrics.statusIcon
                        progress: !row.job || row.job.percent === null ? -1 : row.job.percent / 100
                        shine: true
                    }
                    PentadButton {
                        visible: row.done && !!row.job.folder
                        width: Metrics.controlSmall
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        iconSource: root.icon("folder-open")
                        accessibleName: root.t("Show in folder")
                        onClicked: if (row.done && row.job.folder) Qt.openUrlExternally(root.fileUrl(row.job.folder))
                        PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
                    }
                    PentadButton {
                        visible: row.failed
                        width: Metrics.controlSmall
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        iconSource: root.icon("restart")
                        accessibleName: root.t("Try again")
                        onClicked: if (row.failed) root.retryJob(row.modelData)
                        PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
                    }
                    PentadButton {
                        width: Metrics.controlSmall
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        iconSource: root.icon("close")
                        accessibleName: row.running || row.waiting ? root.t("Stop") : root.t("Remove from the list")
                        onClicked: {
                            if (!root.controller || !row.job) return
                            if (row.running || row.waiting) root.controller.cancel(row.modelData)
                            else root.controller.remove(row.modelData)
                        }
                        PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
                    }
                }
            }
        }
    }
}

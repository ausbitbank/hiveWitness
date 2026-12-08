import QtQuick
import Quickshell
import qs.Common
import qs.Widgets
import "./Logic"

// DesktopWidget.qml — floating desktop surface for HIVE witness stats.
// Hosted by DesktopPluginWrapper, which assigns pluginId / pluginService /
// instanceData / widgetWidth / widgetHeight and owns right-button drag+resize.
//
// Everything below refers to `hd` and its own properties by bare name: in this
// host a root-qualified lookup does not resolve.
//
// Data and layout come from Logic/, shared with Widget.qml, so this card and
// the bar popout always show identical figures.

Item {
    property string pluginId: ""
    property var    pluginService: null
    property string instanceId: ""
    property var    instanceData: null
    property var    screen: null
    property real   widgetWidth: 344
    property real   widgetHeight: 364
    property var    requestResize: null
    property var    clearResize: null

    readonly property real minWidth: 300
    // The panel is ~348px high without a powerdown and ~375px with the active
    // powerdown block. minHeight must clear the taller state or the card clips
    // it; defaultHeight adds a little breathing room. Savings and Last block are
    // their own rows now, so both clearances grew by two lines.
    readonly property real minHeight: 418
    readonly property real defaultWidth: 344
    readonly property real defaultHeight: 430

    // The wrapper assigns pluginService/pluginId from outside, so bindings that
    // read them can never be invalidated. Snapshot the settings and rebind on
    // snap, and refresh it whenever the wrapper hands us new values.
    property var snap: ({})

    function reload() {
        if (!pluginService || !pluginId) { snap = ({}); return }
        var out = {}
        var keys = ["account", "rpcUrl", "rpcFallback", "refreshMinutes", "rankWindow", "cgApiKey", "cgMinutes", "currency", "explorerBase"]
        for (var i = 0; i < keys.length; i++)
            out[keys[i]] = pluginService.loadPluginData(pluginId, keys[i], undefined)
        snap = out
    }

    onPluginServiceChanged: reload()
    onPluginIdChanged: reload()
    Component.onCompleted: reload()

    Connections {
        target: pluginService
        enabled: pluginService !== null
        function onPluginDataChanged(changedId) {
            if (changedId === pluginId) reload()
        }
    }

    HiveLogic {
        id: hd
        poller: false

        account:       (snap.account || "").trim().toLowerCase()
        rpcUrl:        (snap.rpcUrl || "https://api.hive.blog").trim()
        rpcFallback:   (snap.rpcFallback || "").trim()
        cgApiKey:      snap.cgApiKey || ""
        currency:      snap.currency || "usd"
        explorerBase:  (snap.explorerBase || "https://banksia.io").trim()

        // The daemon polls and owns alerts; this card reads the shared snapshot.
        hostService: pluginService
        hostPluginId: pluginId

        refreshMinutes: {
            var n = parseInt(snap.refreshMinutes)
            return isNaN(n) ? 15 : Math.max(5, Math.min(180, n))
        }
        rankWindow: {
            var n = parseInt(snap.rankWindow)
            return isNaN(n) ? 50 : Math.max(10, Math.min(1000, n))
        }
        cgMinutes: {
            var n = parseInt(snap.cgMinutes)
            return isNaN(n) ? 15 : Math.max(10, Math.min(180, n))
        }
    }

    // The soft lift the desktop card needs to read as a floating panel rather
    // than a flat rectangle painted on the wallpaper. Declared before the card
    // and panel so it stays behind them.
    ElevationShadow {
        anchors.fill: parent
        anchors.margins: 4
        level: Theme.elevationLevel2
        targetRadius: Theme.cornerRadiusL
        targetColor: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.94)
        shadowEnabled: Theme.elevationEnabled
    }

    Rectangle {
        id: card
        anchors.fill: parent
        anchors.margins: 4
        radius: Theme.cornerRadiusL
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(Theme.outline.r, Theme.outline.g, Theme.outline.b, 0.55)

        // Declared before the panel so it sits underneath it: the panel's own
        // refresh button has to stay clickable, and everything else falls
        // straight through an Item that accepts no mouse events.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            cursorShape: hd.busy ? Qt.BusyCursor : Qt.PointingHandCursor
            onClicked: hd.requestRefresh()
        }

        // Top-anchored and content-driven, the same sizing the popout relies
        // on. Anchoring left/right sets the width; the height comes from the
        // panel's own implicitHeight, so the card can never disagree with what
        // it is trying to draw.
        HivePanel {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.spacingM
            height: implicitHeight
            logic: hd
            onRefreshRequested: logic.requestRefresh()
        }
    }
}
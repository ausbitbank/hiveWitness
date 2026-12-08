import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

// HiveLogo.qml — the Hive mark, vendored at assets/hive.svg.
//
// One component so the panel and both bar pills cannot drift on sizing or on how
// the error state reads. Sizing is by *height*: the artwork is 220x190, not
// square, so fixing width and height would squash the chevrons. Anything that
// needs the width asks for implicitWidth, which is derived here.
//
// The artwork carries the Hive brand red in its own fill, so it is deliberately
// not tinted to the theme: recolouring a logo makes it a different logo. The
// error state dims it instead of swapping it for a cloud, since a missing chain
// connection is a fact about the *data*, not about which chain it is — the footer
// already carries the specifics.
//
// Falls back to the old hexagon if the file is missing or fails to decode, so a
// partially-synced plugin still shows something rather than a hole.

Item {
    id: logo

    // Height in px. The bar pills pass a smaller value than the panel: the mark
    // is denser than a Material glyph and turns to mush below about 16px.
    property real size: 26

    property bool errored: false

    // 220x190, from the viewBox in assets/hive.svg.
    readonly property real aspect: 220 / 190

    implicitWidth: Math.round(logo.size * logo.aspect)
    implicitHeight: Math.round(logo.size)

    // Only on a hard failure. Testing for "not ready" instead would flash the
    // hexagon for a frame on every start, while the async load is still in flight.
    readonly property bool missing: img.status === Image.Error

    Image {
        id: img
        anchors.fill: parent
        source: Qt.resolvedUrl("../assets/hive.svg")
        // Rasterise at the on-screen size rather than the intrinsic one, so the
        // curves stay clean instead of being scaled down from 220x190.
        sourceSize.width: Math.round(logo.size * logo.aspect) * Math.max(1, Screen.devicePixelRatio)
        sourceSize.height: Math.round(logo.size) * Math.max(1, Screen.devicePixelRatio)
        fillMode: Image.PreserveAspectFit
        smooth: true
        cache: true
        asynchronous: true
        opacity: logo.errored ? 0.4 : 1
        Behavior on opacity {
            NumberAnimation { duration: Theme.shortDuration; easing.type: Theme.standardEasing }
        }
    }

    // Shown only if the asset is missing or undecodable.
    DIcon {
        anchors.fill: parent
        name: "hexagon"
        size: logo.size
        color: logo.errored ? Theme.warning : Theme.primary
        visible: logo.missing
    }
}
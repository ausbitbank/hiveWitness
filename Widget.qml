import QtQuick
import Quickshell
import qs.Common
import qs.Widgets
import qs.Modules.Plugins
import "./Logic"

// Widget.qml — DankBar pill and popout.
//
// All data and layout live in Logic/, shared with DesktopWidget.qml, so the
// popout and the desktop card always show identical figures. This file only
// binds settings and hosts the two bar pills.

PluginComponent {
    id: wiz

    layerNamespacePlugin: "hiveWitness"

    HiveLogic {
        id: hd

        account: (wiz.pluginData.account || "").trim().toLowerCase()
        rpcUrl: (wiz.pluginData.rpcUrl || "https://api.hive.blog").trim()
        rpcFallback: (wiz.pluginData.rpcFallback || "").trim()
        cgApiKey: wiz.pluginData.cgApiKey || ""
        currency: wiz.pluginData.currency || "usd"
        explorerBase: (wiz.pluginData.explorerBase || "https://banksia.io").trim()

        // The bar instance owns notifications so a second (desktop) instance
        // cannot duplicate them. The flags themselves live in settings.
        notificationsEnabled: true
        notifyMissed: hd._flag(wiz.pluginData.notifyMissed)
        notifyRank: hd._flag(wiz.pluginData.notifyRank)
        pluginService: wiz.pluginService
        pluginId: wiz.pluginId

        refreshMinutes: {
            var n = parseInt(wiz.pluginData.refreshMinutes)
            return isNaN(n) ? 15 : Math.max(5, Math.min(180, n))
        }
        rankWindow: {
            var n = parseInt(wiz.pluginData.rankWindow)
            return isNaN(n) ? 50 : Math.max(10, Math.min(1000, n))
        }
        cgMinutes: {
            var n = parseInt(wiz.pluginData.cgMinutes)
            return isNaN(n) ? 15 : Math.max(10, Math.min(180, n))
        }
    }

    readonly property color accent: hd.errorText !== ""
        ? Theme.warning
        : (hd.isWitness ? Theme.primary : Theme.surfaceVariantText)

    // ── What the bar shows ──────────────────────────────────────────────────
    // The rule lives in HiveLogic so both pills and the tests share it.
    readonly property var barParts: hd.barParts(wiz.pluginData.barMode || "rank_votes")

    readonly property string barText: wiz.barParts.join(" · ")

    // ── Bar pill ──────────────────────────────────────────────────────────────
    horizontalBarPill: Component {
        Item {
            implicitWidth: inner.implicitWidth + Theme.spacingS * 2
            implicitHeight: inner.implicitHeight + 4

            Row {
                id: inner
                anchors.centerIn: parent
                spacing: Theme.spacingXS

                HiveLogo {
                    size: Math.max(14, wiz.iconSize - 6)
                    errored: hd.errorText !== ""
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledText {
                    text: wiz.barText
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: wiz.accent
                    // No explicit width. A cap keyed off the pill's own width
                    // feeds back: pill.width follows implicitWidth, which follows
                    // the Row, which follows this text — so the pill collapses to
                    // the logo alone and crops the label to nothing. Let the bar
                    // decide the slot; elide is only a last resort if it does.
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    verticalBarPill: Component {
        Item {
            implicitWidth: inner.implicitWidth + Theme.spacingXS * 2
            implicitHeight: inner.implicitHeight + 4

            Column {
                id: inner
                anchors.centerIn: parent
                spacing: 2

                HiveLogo {
                    size: Math.max(14, wiz.iconSize - 6)
                    errored: hd.errorText !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                // The vertical bar is narrow, so it takes the first part only — the figure a
                // reader actually wants at a glance — rather than stacking a
                // second line and inflating the pill's height.
                StyledText {
                    text: wiz.barParts.length > 0 ? wiz.barParts[0]
                        : (hd.isWitness ? hd.rankText : "--")
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: wiz.accent
                    // Same reasoning as the horizontal pill: no width binding, or
                    // it feeds back through the Column and collapses the pill.
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }

    // ── Popout ────────────────────────────────────────────────────────────────
    // 440 is the measured worst case: savings (with APR) plus an active
    // powerdown plus the last-block row, with the popout header. A fresh install
    // only needs the setup card.
    popoutWidth: 344
    popoutHeight: hd.needsAccount ? 230 : 440

    popoutContent: Component {
        PopoutComponent {
            headerText: "HIVE"
            detailsText: hd.accountName !== "" ? "@" + hd.accountName : ""
            showCloseButton: true
            closePopout: closePopoutFn

            HivePanel {
                id: panel
                width: parent.width
                logic: hd
                onRefreshRequested: logic.refreshAll()
            }
        }
    }

    // Inside an inline Component, root.closePopout does not resolve, so hand the
    // popout a function bound in the enclosing scope instead.
    function closePopoutFn() {
        closePopout()
    }
}
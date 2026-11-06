import QtQuick
import qs.Common
import qs.Widgets

// HivePanel.qml — the one layout, rendered identically by the bar popout and the
// desktop widget. Both hosts pass the same HiveLogic instance as `logic`, so the
// two surfaces cannot show different figures.
//
// Sized by width: it fills whatever the host gives it and lets the Column set
// the height.
//
// implicitHeight matters. An Item defaults its height to implicitHeight, and a
// bare Item would leave that at zero — the bar popout sizes its content from the
// top down, so without this the panel collapses and only the popout's own
// header is left on screen.
//
// Visual language: a witness-rank hero, a portfolio summary, one market chart,
// then progressively quieter balance/stake rows. The tokens below are the only
// place sizes should be changed; every row reads from them. It intentionally
// follows the same visual hierarchy as the other DMS cards so they read as one
// family, while using only Hive witness and market data.

Item {
    id: panel

    implicitHeight: col.implicitHeight + panel.padY * 2

    property var  logic: null
    signal refreshRequested()

    // ── Design tokens ────────────────────────────────────────────────────────
    readonly property real gutter: 4
    readonly property real padX: gutter
    readonly property real padY: 2

    readonly property bool narrow: width < 300
    readonly property real rankSize: narrow ? 28 : 32
    readonly property real rankSizeCompact: narrow ? 18 : 20
    readonly property real valueSize: narrow ? 14 : 15
    readonly property real bodySize: Theme.fontSizeSmall
    readonly property real labelSize: Theme.fontSizeSmall - 1
    readonly property real metaSize: Theme.fontSizeSmall - 2
    readonly property real microSize: Theme.fontSizeSmall - 3

    readonly property real heroGap: narrow ? 8 : 10
    readonly property real rowGap: 6
    readonly property real heroLogoSize: narrow ? 22 : 26
    readonly property real rankIndent: panel.heroLogoSize + panel.heroGap

    readonly property color mutedText:
        Qt.rgba(Theme.surfaceVariantText.r, Theme.surfaceVariantText.g,
                Theme.surfaceVariantText.b, 0.86)
    readonly property color faintText:
        Qt.rgba(Theme.surfaceVariantText.r, Theme.surfaceVariantText.g,
                Theme.surfaceVariantText.b, 0.78)

    readonly property color accent: logic === null ? Theme.surfaceVariantText
        : (logic.errorText !== "" ? Theme.warning
        : (logic.isWitness ? Theme.primary : Theme.surfaceVariantText))

    readonly property bool heroNumeric: logic !== null && logic.rank > 0

    // ── Summary figures ──────────────────────────────────────────────────────
    readonly property string heroVotesText: {
        if (logic === null) return "—"
        if (!logic.isWitness) return "not a witness"
        return logic.compact(logic.votesHp) + " HP votes"
    }

    readonly property string accountLine: {
        if (logic === null) return ""
        if (!logic.isWitness) return logic.accountName
        var s = logic.accountName + " · " + logic.shareOfSupply.toFixed(2) + "%"
        if (logic.witnessCount > 0)
            s += " · " + logic.fmt(logic.witnessCount) + " witnesses"
        return s
    }

    readonly property string valueText:
        logic === null ? "" : (logic.valueValid ? logic.money(logic.totalValue) : "—")

    readonly property string valueMoveText: {
        if (logic === null || !logic.valueValid || Math.abs(logic.valueMove24h) < 0.005)
            return ""
        var n = logic.valueMove24h
        return (n > 0 ? "▲ " : "▼ ") + Math.abs(n).toFixed(2) + "%"
    }

    readonly property color valueMoveColor:
        logic === null ? Theme.surfaceVariantText
        : (logic.valueMove24h > 0 ? Theme.success
        : (logic.valueMove24h < 0 ? Theme.error : Theme.surfaceVariantText))

    readonly property string priceLine: {
        if (logic === null) return ""
        if (logic.price <= 0) return "HIVE —"
        return "HIVE " + logic.money4(logic.price) + " · " + logic.priceLabel
    }

    readonly property string trendMoveText: {
        if (logic === null || !logic.cgHave) return ""
        var n = logic.change7d
        return (n > 0 ? "▲ " : (n < 0 ? "▼ " : ""))
            + Math.abs(n).toFixed(2) + "%"
    }

    readonly property color trendColor: {
        if (logic === null || !logic.cgHave) return Theme.surfaceVariantText
        return logic.change7d > 0 ? Theme.success
            : (logic.change7d < 0 ? Theme.error : Theme.surfaceVariantText)
    }

    // Prices are plotted in raw USD because that is what CoinGecko returns; the
    // display currency is applied only to the tooltip and the price row. If a
    // non-dollar rate is missing, the tooltip is withheld rather than labelling
    // USD figures with the wrong symbol.
    readonly property var sparkTooltip: {
        if (logic === null || !logic.cgHave) return []
        if (logic.needsRate && logic.fxRate <= 0) return []
        var out = []
        var rate = logic.fxRate > 0 ? logic.fxRate : 1
        for (var i = 0; i < logic.spark.length; i++)
            out.push(logic.money4(logic.spark[i] * rate))
        return out
    }

    // ── Footer state ─────────────────────────────────────────────────────────
    readonly property bool isLive:
        logic !== null && logic.hasAccount
        && logic.errorText === "" && logic.cgError === ""

    readonly property color liveColor:
        logic === null ? Theme.surfaceVariantText
        : (logic.errorText !== "" || logic.cgError !== "" ? Theme.warning
        : (logic.hasAccount ? Theme.success : Theme.surfaceVariantText))

    readonly property string statusText: {
        if (logic === null) return ""
        if (logic.errorText !== "") return logic.errorText
        if (logic.cgError !== "") return "market: " + logic.cgError
        var t = logic.chainTime
        return (panel.isLive ? "live · " : "") + "chain "
            + (t ? t.replace("T", " ").replace("Z", "") : "—")
    }

    readonly property string footerMeta: {
        if (logic === null) return ""
        var s = logic.updated ? "updated " + logic.updated : "not fetched yet"
        if (logic.cgUpdated > 0) s += "   ·   market " + logic._stamp(logic.cgUpdated)
        return s
    }

    // ── Small shared components ──────────────────────────────────────────────
    component StatRow: Row {
        id: sr
        property string label: ""
        property string value: ""
        property color valueColor: Theme.surfaceText
        property real labelShare: 0.52
        spacing: Theme.spacingS

        StyledText {
            text: sr.label
            font.pixelSize: panel.labelSize
            color: panel.mutedText
            width: (sr.width - sr.spacing) * sr.labelShare
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
        }

        StyledText {
            text: sr.value
            font.pixelSize: panel.labelSize
            font.weight: Font.DemiBold
            color: sr.valueColor
            width: (sr.width - sr.spacing) * (1 - sr.labelShare)
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // A compact tinted pill for a signed move. The suffix ("24h", "7d") stays
    // quieter than the number, like the other compact pills in the card.
    component TrendPill: Rectangle {
        id: pill
        property string label: ""
        property string suffix: ""
        property color tint: Theme.surfaceVariantText
        width: pillRow.implicitWidth + 14
        height: 20
        radius: 10
        color: Qt.rgba(pill.tint.r, pill.tint.g, pill.tint.b, 0.13)
        border.width: 1
        border.color: Qt.rgba(pill.tint.r, pill.tint.g, pill.tint.b, 0.24)

        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 5

            StyledText {
                text: pill.label
                font.pixelSize: panel.labelSize
                font.weight: Font.DemiBold
                color: pill.tint
                wrapMode: Text.NoWrap
            }

            StyledText {
                text: pill.suffix
                font.pixelSize: panel.microSize
                color: Qt.rgba(pill.tint.r, pill.tint.g, pill.tint.b, 0.70)
                wrapMode: Text.NoWrap
            }
        }
    }

    component Rule: Rectangle {
        width: parent ? parent.width : 0
        height: 1
        color: Qt.rgba(Theme.surfaceVariant.r, Theme.surfaceVariant.g,
                       Theme.surfaceVariant.b, 0.72)
    }

    // Entrance is a short fade-and-lift rather than a hard swap. The popout's
    // own open/close animation belongs to DMS; this only softens the panel
    // appearing inside it.
    property bool _entered: false
    Component.onCompleted: _entered = true

    Column {
        id: col
        x: panel.padX
        y: panel.padY + (panel._entered ? 0 : 6)
        width: Math.max(0, panel.width - panel.padX * 2)
        spacing: Theme.spacingXS
        opacity: panel._entered ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }

        Column {
            width: parent.width
            spacing: panel.rowGap

            // ── Hero: logo · rank badge · votes/account ─────────────────────
            Item {
                width: parent.width
                height: Math.max(panel.heroLogoSize, rankBadge.height,
                                 infoCol.implicitHeight)

                HiveLogo {
                    id: icon
                    size: panel.heroLogoSize
                    errored: logic !== null && logic.errorText !== ""
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    id: rankBadge
                    anchors.left: icon.right
                    anchors.leftMargin: panel.heroGap
                    anchors.verticalCenter: parent.verticalCenter
                    width: rankText.implicitWidth + 14
                    height: rankText.implicitHeight + 4
                    radius: Theme.cornerRadiusS
                    color: Qt.rgba(panel.accent.r, panel.accent.g, panel.accent.b, 0.10)
                    border.width: 1
                    border.color: Qt.rgba(panel.accent.r, panel.accent.g,
                                          panel.accent.b, 0.20)

                    StyledText {
                        id: rankText
                        anchors.centerIn: parent
                        text: logic === null ? "—" : logic.rankText
                        font.pixelSize: panel.heroNumeric
                            ? panel.rankSize : panel.rankSizeCompact
                        font.weight: Font.Bold
                        font.letterSpacing: -0.6
                        color: panel.accent
                    }
                }

                Column {
                    id: infoCol
                    width: Math.max(0, parent.width - rankBadge.x - rankBadge.width
                                    - panel.heroGap)
                    anchors.left: rankBadge.right
                    anchors.leftMargin: panel.heroGap
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0

                    StyledText {
                        width: parent.width
                        text: panel.heroVotesText
                        font.pixelSize: panel.valueSize
                        font.weight: Font.DemiBold
                        color: logic !== null && logic.isWitness
                            ? Theme.surfaceText : panel.mutedText
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }

                    StyledText {
                        width: parent.width
                        text: panel.accountLine
                        font.pixelSize: panel.metaSize
                        color: panel.mutedText
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }
            }

            // ── Portfolio summary ───────────────────────────────────────────
            // The second hero, not another stat row: the total sits at the
            // value scale and the 24h move is one pill beside it.
            Column {
                width: parent.width
                spacing: 1

                Item {
                    width: parent.width
                    height: Math.max(portfolioLabel.implicitHeight,
                                     portfolioValue.implicitHeight,
                                     valuePill.height)

                    StyledText {
                        id: portfolioLabel
                        text: "PORTFOLIO"
                        font.pixelSize: panel.microSize
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.1
                        color: panel.faintText
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    TrendPill {
                        id: valuePill
                        visible: panel.valueMoveText !== ""
                        label: panel.valueMoveText
                        suffix: "24h"
                        tint: panel.valueMoveColor
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    StyledText {
                        id: portfolioValue
                        text: panel.valueText
                        font.pixelSize: panel.valueSize
                        font.weight: Font.DemiBold
                        color: logic !== null && logic.valueValid
                            ? Theme.surfaceText : panel.mutedText
                        anchors.right: valuePill.visible ? valuePill.left : parent.right
                        anchors.rightMargin: valuePill.visible ? Theme.spacingS : 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, (valuePill.visible ? valuePill.x : parent.width)
                                        - portfolioLabel.width - Theme.spacingS)
                        horizontalAlignment: Text.AlignRight
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }

                StyledText {
                    width: parent.width
                    text: panel.priceLine
                    font.pixelSize: panel.metaSize
                    color: panel.faintText
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    text: logic !== null ? logic.fxText : ""
                    visible: logic !== null && logic.fxText !== ""
                    font.pixelSize: panel.microSize
                    color: panel.faintText
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }

            // ── Price chart: 7 days ─────────────────────────────────────────
            // Aligned to the rank number so the chart belongs to the headline rather
            // than floating at the panel edge.
            Column {
                width: parent.width
                spacing: 3
                visible: logic !== null && logic.cgHave

                Item {
                    width: parent.width
                    height: Math.max(chartLabel.implicitHeight, chartPill.height)

                    StyledText {
                        id: chartLabel
                        text: "PRICE · 7 DAYS"
                        font.pixelSize: panel.microSize
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.1
                        color: panel.faintText
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    TrendPill {
                        id: chartPill
                        visible: panel.trendMoveText !== ""
                        label: panel.trendMoveText
                        suffix: "7d"
                        tint: panel.trendColor
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Sparkline {
                    x: panel.rankIndent
                    width: Math.max(0, parent.width - panel.rankIndent)
                    height: 34
                    values: logic === null ? [] : logic.spark
                    tooltipLabels: panel.sparkTooltip
                    lineColor: panel.trendColor
                }
            }
        }

        Rule {}

        // ── Balances and witness stake ──────────────────────────────────────
        Column {
            width: parent.width
            spacing: 2

            StyledText {
                text: "BALANCES"
                font.pixelSize: panel.microSize
                font.weight: Font.DemiBold
                font.letterSpacing: 1.1
                color: panel.faintText
            }

            StatRow {
                width: parent.width
                label: "Liquid"
                labelShare: 0.20
                value: logic === null ? ""
                    : logic.hiveBalance.toFixed(3) + " HIVE"
                      + (logic.hiveSavings > 0
                         ? " +" + logic.hiveSavings.toFixed(3) + " sav" : "")
                      + "   ·   " + logic.hbdBalance.toFixed(3) + " HBD"
                      + (logic.hbdSavings > 0
                         ? " +" + logic.hbdSavings.toFixed(3) + " sav" : "")
            }

            StatRow {
                width: parent.width
                label: "Staked"
                value: logic !== null ? logic.fmt(logic.stakeHp) + " HP" : "—"
            }

            StatRow {
                width: parent.width
                label: "Delegated out"
                value: logic !== null ? logic.fmt(logic.delegatedHp) + " HP" : "—"
            }

            StatRow {
                width: parent.width
                label: "Missed blocks"
                value: logic !== null && logic.isWitness
                    ? logic.fmt(logic.missedBlocks) : "—"
                valueColor: logic !== null && logic.missedBlocks > 0
                    ? Theme.warning : Theme.surfaceText
            }

            // Powerdown is a time-sensitive exception, so it gets a tinted block
            // while it is running and a single quiet row when it is not.
            Rectangle {
                width: parent.width
                height: powerdownCol.implicitHeight + 12
                radius: Theme.cornerRadiusS
                visible: logic !== null && logic.poweringDown
                color: Qt.rgba(Theme.warning.r, Theme.warning.g, Theme.warning.b, 0.08)
                border.width: 1
                border.color: Qt.rgba(Theme.warning.r, Theme.warning.g,
                                      Theme.warning.b, 0.20)

                Column {
                    id: powerdownCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 1

                    Item {
                        width: parent.width
                        height: Math.max(powerdownLabel.implicitHeight,
                                         powerdownAmount.implicitHeight)

                        StyledText {
                            id: powerdownLabel
                            text: "Powerdown"
                            font.pixelSize: panel.microSize
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.1
                            color: Theme.warning
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            id: powerdownAmount
                            text: logic === null ? "" : logic.powerdownAmount
                            font.pixelSize: panel.labelSize
                            font.weight: Font.DemiBold
                            color: Theme.warning
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - powerdownLabel.width
                                            - Theme.spacingS)
                            horizontalAlignment: Text.AlignRight
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                    }

                    StyledText {
                        width: parent.width
                        text: logic === null ? "" : logic.powerdownWhen
                        font.pixelSize: panel.metaSize
                        color: panel.mutedText
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }
            }

            StatRow {
                width: parent.width
                visible: logic === null || !logic.poweringDown
                label: "Powerdown"
                value: "none"
                valueColor: panel.mutedText
            }
        }

        Rule {}

        // ── Footer: state, chain/freshness, refresh ────────────────────────
        Row {
            width: parent.width
            spacing: panel.rowGap

            Rectangle {
                width: 6
                height: 6
                radius: 3
                color: panel.liveColor
                opacity: logic !== null && logic.loading ? 0.45 : 1
                anchors.verticalCenter: parent.verticalCenter
                Behavior on opacity {
                    NumberAnimation { duration: 180 }
                }
            }

            StyledText {
                text: panel.statusText
                font.pixelSize: panel.metaSize
                color: logic !== null && (logic.errorText !== "" || logic.cgError !== "")
                    ? Theme.warning : panel.faintText
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                width: Math.max(0, parent.width - 6 - refreshBox.width
                                - parent.spacing * 2)
                anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
                id: refreshBox
                width: 26
                height: 26
                radius: Theme.cornerRadiusS
                color: refreshMa.pressed ? Theme.buttonPressed
                    : (refreshMa.containsMouse ? Theme.buttonHover : Theme.buttonBg)
                border.width: 1
                border.color: refreshMa.containsMouse
                    ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)
                    : Qt.rgba(Theme.outline.r, Theme.outline.g, Theme.outline.b, 0.35)
                anchors.verticalCenter: parent.verticalCenter
                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                DankIcon {
                    id: refreshIcon
                    name: logic !== null && logic.loading ? "sync" : "refresh"
                    size: 15
                    color: refreshMa.enabled ? Theme.buttonText : Theme.surfaceVariantText
                    anchors.centerIn: parent

                    RotationAnimator on rotation {
                        running: logic !== null && logic.loading
                        from: 0
                        to: 360
                        duration: 900
                        loops: Animation.Infinite
                        onRunningChanged: if (!running) refreshIcon.rotation = 0
                    }
                }

                MouseArea {
                    id: refreshMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: logic !== null && !logic.loading
                    onClicked: panel.refreshRequested()
                }
            }
        }

        StyledText {
            width: parent.width
            text: panel.footerMeta
            font.pixelSize: panel.microSize
            color: panel.faintText
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
    }
}

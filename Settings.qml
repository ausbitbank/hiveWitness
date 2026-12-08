import QtQuick
import Quickshell
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "hiveWitness"

    StyledText {
        text: "HIVE Witness"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        text: "Two sources feed this widget. The Hive JSON-RPC node supplies the witness record, balances and chain constants in one batched call per refresh. CoinGecko supplies the USD price, the 7-day series behind the sparkline, and the rate that converts USD into the display currency below. If CoinGecko is unreachable the node's own HBD ticker takes over as the price."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledRect {
        width: parent.width
        height: 1
        color: Theme.surfaceVariant
    }

    StringSetting {
        settingKey: "account"
        label: "Account"
        description: "The Hive account to display (required). The widget stays empty until this is set. Witness stats only appear if this account is a witness; a plain account still shows balances and stake."
        placeholder: "your-hive-account"
        defaultValue: ""
    }

    StringSetting {
        settingKey: "rpcUrl"
        label: "RPC node"
        description: "Any Hive JSON-RPC endpoint. api.hive.blog is the public default."
        placeholder: "https://api.hive.blog"
        defaultValue: "https://api.hive.blog"
    }

    StringSetting {
        settingKey: "rpcFallback"
        label: "Fallback RPC node"
        description: "Optional. Tried once if the primary node fails with a connection error, bad JSON or an RPC error. Leave blank to disable. Include https://."
        placeholder: "optional"
        defaultValue: ""
    }

    StringSetting {
        settingKey: "explorerBase"
        label: "Explorer"
        description: "Where the account name, rank badge and footer link open. Defaults to banksia.io, which has both account and witness pages; any explorer using /@name and /witness/name routes will work. Include https://."
        placeholder: "https://banksia.io"
        defaultValue: "https://banksia.io"
    }

    StyledRect {
        width: parent.width
        height: 1
        color: Theme.surfaceVariant
    }

    SliderSetting {
        settingKey: "refreshMinutes"
        label: "Refresh interval"
        description: "Witness votes and balances move slowly. Five minutes is the floor."
        defaultValue: 15
        minimum: 5
        maximum: 180
        unit: "min"
        leftIcon: "refresh"
        rightIcon: "hourglass_bottom"
    }

    SliderSetting {
        settingKey: "rankWindow"
        label: "Rank window"
        description: "How many witnesses to pull in the main call. The account is almost always inside this. Outside it, a short binary search over the vote-ordered list finds the true rank."
        defaultValue: 50
        minimum: 10
        maximum: 1000
        leftIcon: "military_tech"
        rightIcon: "expand_more"
    }

    StyledRect {
        width: parent.width
        height: 1
        color: Theme.surfaceVariant
    }

    StyledText {
        text: "Bar display"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.DemiBold
        color: Theme.surfaceText
    }

    SelectionSetting {
        settingKey: "barMode"
        label: "Bar pill contents"
        description: "What the DankBar pill shows. The popout and the desktop card always show everything regardless of this — it only affects the bar. A vertical bar is narrow, so it takes the first item only. For a non-witness account, the value modes show portfolio value and the rank modes show the account name."
        options: [
            { label: "Rank · votes in Hive Power", value: "rank_votes" },
            { label: "Rank · value", value: "rank_value" },
            { label: "Rank only", value: "rank" },
            { label: "Value only", value: "value" }
        ]
        defaultValue: "rank_votes"
    }

    StyledRect {
        width: parent.width
        height: 1
        color: Theme.surfaceVariant
    }

    StyledText {
        text: "Notifications"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.DemiBold
        color: Theme.surfaceText
    }

    ToggleSetting {
        settingKey: "notifyMissed"
        label: "Missed-block alerts"
        description: "Notify when the witness's lifetime missed-block count increases between successful polls. Baselines persist across restarts, so a change that happened while the shell was off is reported. Alerts use the chain refresh interval, so a shorter interval makes them timelier."
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "notifyRank"
        label: "Rank-change alerts"
        description: "Notify when the witness rank changes between successful polls. The plugin daemon sends alerts once, no matter how many bars or desktop cards are open."
        defaultValue: false
    }

    SliderSetting {
        settingKey: "alertCooldown"
        label: "Rank alert cooldown"
        description: "Minimum minutes between rank-change notifications. Missed-block alerts are never held back. Zero disables the cooldown."
        defaultValue: 30
        minimum: 0
        maximum: 180
        unit: "min"
        leftIcon: "notifications_paused"
        rightIcon: "hourglass_bottom"
    }

    StyledText {
        text: "Alerts are sent through dms notify and are off by default. The plugin daemon polls once and shares one snapshot with every bar and desktop card, so a second surface cannot duplicate a request or an alert. Rank changes are only reported when both the previous and current rank are known, so a failed or still-searching lookup cannot invent a move."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledText {
        width: parent.width
        textFormat: Text.StyledText
        linkColor: Theme.primary
        text: '<a href="test">Send a test notification</a> to confirm alerts reach your desktop. It uses the same dms notify path as the real events.'
        onLinkActivated: Quickshell.execDetached(["dms", "notify", "-a", "HIVE Witness",
                                                  "-u", "normal", "HIVE Witness test alert",
                                                  "Missed-block and rank-change alerts are wired up."])
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    StyledRect {
        width: parent.width
        height: 1
        color: Theme.surfaceVariant
    }

    StyledText {
        text: "Currency, price and sparkline"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.DemiBold
        color: Theme.surfaceText
    }

    SelectionSetting {
        settingKey: "currency"
        label: "Display currency"
        description: "Every money figure on the card — total value, HIVE price, the powerdown drip — is converted into this currency, and HBD is converted with it. The rate comes from a dedicated FX provider (ECB reference rates, with a second source as backup) rather than being crossed through HIVE, since HIVE is not quoted in most of these currencies. The card names the rate it used. Percentages are unaffected, since they are ratios."
        options: [
            { label: "USD · US dollar", value: "usd" },
            { label: "AUD · Australian dollar", value: "aud" },
            { label: "NZD · New Zealand dollar", value: "nzd" },
            { label: "CAD · Canadian dollar", value: "cad" },
            { label: "GBP · Pound sterling", value: "gbp" },
            { label: "EUR · Euro", value: "eur" }
        ]
        defaultValue: "usd"
    }

    SliderSetting {
        settingKey: "cgMinutes"
        label: "Market refresh"
        description: "CoinGecko is rate limited on its keyless endpoint, so it polls on its own slower clock. Ten minutes is the floor."
        defaultValue: 15
        minimum: 10
        maximum: 180
        unit: "min"
        leftIcon: "show_chart"
        rightIcon: "hourglass_bottom"
    }

    StringSetting {
        settingKey: "cgApiKey"
        label: "CoinGecko API key"
        description: "Optional. Leave blank and the public endpoint works as-is. A demo key raises the rate limit, which matters if you drop the market refresh to ten minutes. Sent as the x-cg-demo-api-key header."
        placeholder: "optional"
        defaultValue: ""
    }

    StyledText {
        text: "Value is the HIVE side — liquid, savings, rewards, vesting balance and your Hive Power — priced at the CoinGecko rate, plus the HBD side. Hive Power counts as HIVE directly: the vesting pool holds an equal amount of HIVE behind every VEST. The HIVE price line says coingecko or node ticker so you always know which one is live."
    }

    StyledText {
        text: "Both price sources quote in USD and the display currency is applied once, on the way out, so the price, the sparkline and the node fallback can never disagree about what a HIVE is worth. HBD is pegged to the dollar, so it is converted by that same rate rather than added at 1:1 — otherwise an HBD holding would read as the wrong number by the whole exchange rate. Percentage figures need no conversion at all, since they are ratios of a single series. In a non-dollar display the card names the rate it used, under the price."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledRect {
        width: parent.width
        height: 1
        color: Theme.surfaceVariant
    }

    StyledText {
        text: "How the numbers are worked out"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.DemiBold
        color: Theme.surfaceText
    }

    StyledText {
        text: "Vote weight and Hive Power both come off the chain as VESTS, so they are converted with total_vesting_fund_hive / total_vesting_shares — the node's own HP-per-VEST rate, refreshed every poll. Witness votes are stored scaled by 1e6 and divided out. Staked HP is vesting_shares minus delegated_vesting_shares plus received_vesting_shares."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledText {
        text: "Powerdown shows one cycle, not the whole schedule. Hive withdraws once a week at exactly vesting_withdraw_rate, so that rate — converted to HP and priced — is the amount that lands next, and the countdown is time to next_vesting_withdrawal. The remaining schedule is shown as cycles left and an end date: the last drip is (cycles left − 1) weekly intervals after the next one, in UTC. Chain timestamps arrive without a zone suffix and are read as UTC."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledText {
        text: "Role is read from the witness schedule: the node reports how many elected witnesses a round holds, so the label under your name follows the chain rather than a hard-coded 20. The extra standby slot is chosen per round, so backups are not labelled by rank. Last block is the gap between the chain head and your last_confirmed_block_num, converted at three seconds per block; more than two full 21-block rounds (about two minutes) is highlighted for elected witnesses, while backups legitimately wait longer. Missed total is the lifetime cumulative count."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledText {
        text: "HBD savings APR is the chain's hbd_interest_rate in basis points (800 = 8.00%), shown only when there is HBD in savings. It is the current consensus rate, not a projection of future payments."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledText {
        text: "The 24h figure shows both the absolute change in the display currency and the percentage. It is the 24h price move applied to your current balances, weighted by exposure — the HBD side does not move. It is a price move, not a portfolio delta: it cannot see deposits, withdrawals or the powerdown drip, since Hive cannot report an account's balance as of a past block. The 7d figure under the sparkline is the plain price change across the window. The footer shows fetch ages; chain data is stale after two refresh intervals (minimum 15 minutes) and market data after two market intervals (minimum 30 minutes), highlighted in the warning colour."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        width: parent.width
        wrapMode: Text.WordWrap
    }

    StyledRect {
        width: parent.width
        height: 1
        color: Theme.surfaceVariant
    }

    StyledText {
        text: "Links"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.DemiBold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        textFormat: Text.StyledText
        linkColor: Theme.primary
        text: 'Account and witness pages open on the configured explorer — <a href="https://banksia.io">banksia.io</a> by default. Source, issues and release notes live at <a href="https://github.com/ausbitbank/hiveWitness">github.com/ausbitbank/hiveWitness</a>.'
        onLinkActivated: url => Qt.openUrlExternally(url)
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }
}
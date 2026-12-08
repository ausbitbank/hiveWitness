import QtQuick
import Quickshell
import Quickshell.Io
import qs.Services

// HiveLogic.qml — the single data layer for the hiveWitness plugin.
//
// Widget.qml (bar pill + popout) and DesktopWidget.qml both instantiate this as
// `hd`, and Logic/HivePanel.qml renders it. There is exactly one copy of every
// calculation, so the two surfaces cannot drift apart.
//
// Two independent sources are polled:
//   * Hive JSON-RPC  — witness record, balances, chain constants, HBD ticker
//   * CoinGecko      — the USD price and a 7d series for the sparkline
//   * FX providers   — the rate that turns USD into the display currency
// They are kept separate on purpose: if CoinGecko is down or rate-limits us,
// the witness figures still render and the price falls back to the node's.
//
// Chain timestamps come back as naive UTC strings ("2026-10-13T06:33:12") with
// no zone suffix. new Date() would read those as *local* time, which is wrong by
// the host's UTC offset, so every parse goes through _utcMs().
//
// Money is quoted in USD throughout and converted on the way out. The series, the
// node fallback and the FX rate therefore cannot disagree about what a HIVE is
// worth, and percentage moves need no conversion at all, being ratios.

Item {
    id: hd

    // ── Config, bound by the host from plugin settings ──────────────────────
    // Empty on purpose: a fresh install must never display someone else's
    // account. The host prompts the user to set one.
    property string account:       ""
    readonly property string accountName: String(hd.account || "").trim().toLowerCase()
    readonly property bool needsAccount: hd.accountName === ""
    property string rpcUrl:        "https://api.hive.blog"
    // Optional second node, tried once if the primary fails for any reason.
    property string rpcFallback:   ""
    property int    refreshMinutes: 15
    property int    rankWindow:     50
    property string cgApiKey:       ""
    property int    cgMinutes:      15
    property string currency:       "usd"
    // Where the account name, rank badge and footer link point. Banksia is the
    // default because it has both the account page and a witness page; any
    // explorer that keeps the same /@name and /witness/name routes will do.
    property string explorerBase:  "https://banksia.io"

    // The daemon is the single poller. Bar and desktop instances set this false
    // and render the snapshot the daemon publishes through plugin global vars.
    property bool   poller:         true
    readonly property string shareNamespace: hd.hostPluginId !== "" ? hd.hostPluginId : "hiveWitness"

    // A descriptive agent is both honest and easier for API operators to
    // identify. Avoid impersonating a browser.
    readonly property string userAgent: "hiveWitness/2.8.0 (DankMaterialShell plugin)"

    // ── Display currency ────────────────────────────────────────────────────
    // Keyed by the lowercase code CoinGecko takes in vs_currency. Every entry is
    // a code we actually request, not a format hint — there is no lookup table
    // standing in for a rate we do not have.
    readonly property var currencies: ({
        "usd": { label: "USD · US dollar",          symbol: "$"   },
        "aud": { label: "AUD · Australian dollar",  symbol: "A$"  },
        "nzd": { label: "NZD · New Zealand dollar", symbol: "NZ$" },
        "cad": { label: "CAD · Canadian dollar",    symbol: "C$"  },
        "gbp": { label: "GBP · Pound sterling",     symbol: "£"   },
        "eur": { label: "EUR · Euro",               symbol: "€"   }
    })

    // A hand-edited or stale setting must never reach a URL, so the code is
    // validated against the table and anything unknown falls back to USD.
    readonly property string curCode: {
        var c = String(hd.currency || "").trim().toLowerCase()
        return hd.currencies[c] ? c : "usd"
    }
    readonly property string curSymbol: hd.currencies[hd.curCode].symbol

    // USD needs no rate at all, which is also why it never blanks on a fetch.
    readonly property bool needsRate: hd.curCode !== "usd"

    // ── FX: display currency per 1 USD ──────────────────────────────────────
    property real usdRate: 0
    readonly property real fxRate: hd.needsRate ? hd.usdRate : 1

    // ── Live state ─────────────────────────────────────────────────────────
    property bool   loading:     false
    property string errorText:   ""
    property string updated:     ""
    // Epoch ms of the last successful chain poll, for stale detection. updated
    // stays the short HH:MM string used by the daemon IPC.
    property real   nodeUpdated: 0
    property var    witness:     ({})
    property var    acc:         ({})
    property var    gp:          ({})
    property var    ticker:      ({})
    property var    schedule:    ({})
    property int    witnessCount: 0
    property int    rank:        -1
    property real   _now:        0

    // Which node actually served the last successful poll, and whether this
    // poll has already spent its one fallback attempt.
    property string activeRpc:   ""
    property int    _rpcAttempt: 0

    // Notifications. Only the daemon sets notificationsEnabled; consumers leave
    // it false, so one poll cannot produce two alerts.
    property bool notificationsEnabled: false
    property bool notifyMissed: false
    property bool notifyRank: false
    // Minimum minutes between rank-change alerts. Missed-block alerts are never
    // held back. 0 disables the cooldown.
    property int alertCooldown: 30
    property real _lastRankNotify: 0
    // Optional host services, used to persist the alert baselines across shell
    // restarts. The data layer still works without them (in-memory only).
    property var hostService: null
    property string hostPluginId: ""
    property bool _alertStateLoaded: false
    // -1 means "no baseline yet": the first successful poll only records the
    // starting values and never notifies.
    property int _prevMissed: -1
    property int _prevRank: -1

    property int _lo:    -1
    property int _hi:    -1
    property int _steps: 0

    property bool   cgLoading: false
    property string marketError: ""
    property var    cgRaw:     ({})
    property real   cgUpdated: 0
    // When the last market request was launched, not when it succeeded. The
    // manual-refresh guard must still hold after a failure, or every click
    // retries a rate-limited endpoint.
    property real   cgAsked:   0

    property bool   fxLoading: false
    property string fxError:   ""
    property string fxAsked:   ""
    // Whether this poll has already spent its one attempt on the fallback, so a
    // second failure stops instead of ping-ponging between the two providers.
    property bool   fxAltTried: false

    // One spinner for every source: a manual refresh now updates the chain, the
    // market series and the FX rate together, so the button must stay busy until
    // all three have settled.
    readonly property bool busy: hd.loading || hd.cgLoading || hd.fxLoading

    // ── Parsing helpers ────────────────────────────────────────────────────
    function _num(v) {
        if (v === undefined || v === null) return 0
        if (typeof v === "number") return isNaN(v) ? 0 : v
        var n = parseFloat(String(v).trim().split(" ")[0])
        return isNaN(n) ? 0 : n
    }

    // Naive UTC timestamp -> epoch ms. Tags a bare ISO string with Z so the
    // engine cannot mistake it for local time.
    function _utcMs(iso) {
        if (!iso) return 0
        var s = String(iso).trim()
        if (!/(Z|[+-]\d{2}:?\d{2})$/.test(s)) s += "Z"
        var t = Date.parse(s)
        return isNaN(t) ? 0 : t
    }

    function fmt(n) {
        if (!isFinite(n)) return "—"
        return Number(n).toLocaleString(Qt.locale(), "f", 0)
    }

    function _r(x) {
        return String(Math.round(x * 100) / 100)
    }

    function compact(n) {
        var a = Math.abs(n)
        if (a >= 1e9) return _r(n / 1e9) + "B"
        if (a >= 1e6) return _r(n / 1e6) + "M"
        if (a >= 1e3) return _r(n / 1e3) + "K"
        return _r(n)
    }

    // Token counts read best grouped in full, compacted once they get long.
    function hive(n) {
        if (!isFinite(n) || n <= 0) return "0"
        if (n < 1e6) return fmt(n)
        return compact(n)
    }

    // Balance rows need more precision than fmt() but cannot afford a full
    // "52,156.609" next to a second asset and an APR. Keep exact three-decimal
    // values below 10k, then compact so the row never loses its second figure.
    function amount(n) {
        if (!isFinite(n)) return "—"
        if (Math.abs(n) >= 1e4) return compact(n)
        var parts = n.toFixed(3).split(".")
        parts[0] = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ",")
        return parts.join(".")
    }

    // Money is converted into the display currency on the way in, so only the
    // symbol belongs here.
    function money(n) {
        if (!isFinite(n)) return "—"
        if (Math.abs(n) >= 1000)
            return hd.curSymbol + Math.round(n).toLocaleString(Qt.locale(), "f", 0)
        return hd.curSymbol + n.toFixed(2)
    }

    function pct(n) {
        if (!isFinite(n)) return "—"
        return (n >= 0 ? "+" : "") + n.toFixed(2) + "%"
    }

    // Price needs more precision than a dollar figure.
    function money4(n) {
        if (!isFinite(n) || n <= 0) return "—"
        return hd.curSymbol + n.toFixed(4)
    }

    // "1 USD = 1.4372 AUD" — the conversion the money figures above are actually
    // using, so a non-dollar display never hides the fact that HBD was repriced.
    readonly property string fxText: hd.fxRate > 0 && hd.needsRate
        ? "1 USD = " + hd.fxRate.toFixed(4) + " " + hd.curCode.toUpperCase() : ""

    // Missing FX is worth shouting about even when the price poll succeeded: the
    // figures are not wrong so much as absent, and "—" alone would not say why.
    readonly property string fxErrorText: {
        if (!hd.needsRate) return ""
        return hd.fxError !== "" ? hd.fxError
            : (hd.fxRate <= 0 ? "no " + hd.curCode.toUpperCase() + " rate" : "")
    }

    // The footer shows one market line, so the FX complaint leads: it is the one
    // that blanks the money rows.
    readonly property string cgError: hd.fxErrorText !== "" ? hd.fxErrorText : hd.marketError

    function _stamp(ms) {
        var dt = new Date(ms)
        var p = function (n) { return (n < 10 ? "0" : "") + n }
        return p(dt.getHours()) + ":" + p(dt.getMinutes())
    }

    // A coarse "how long ago" for the chain clock. Read against the same _now
    // tick as the powerdown countdown, so the footer cannot go stale between
    // polls. Negative deltas (a node whose clock is slightly ahead) read as now.
    function ago(ms) {
        if (!isFinite(ms)) return ""
        var s = Math.max(0, Math.round(ms / 1000))
        if (s < 90) return s + "s ago"
        var m = Math.round(s / 60)
        if (m < 90) return m + "m ago"
        var h = Math.round(m / 60)
        if (h < 48) return h + "h ago"
        return Math.round(h / 24) + "d ago"
    }

    // A short, UTC calendar date for the end of a powerdown. Chain timestamps
    // are UTC; using UTC here keeps the date deterministic across host zones.
    function _shortDate(ms) {
        if (!isFinite(ms) || ms <= 0) return ""
        var d = new Date(ms)
        var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                      "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return d.getUTCDate() + " " + months[d.getUTCMonth()] + " "
            + String(d.getUTCFullYear()).slice(2)
    }

    // Data is stale once it is older than two refresh windows (with a floor so
    // the default 15-minute clocks are not jumpy).
    function _stale(ageMs, minutes, floorMs) {
        if (!isFinite(ageMs) || ageMs < 0) return false
        return ageMs > Math.max(2 * minutes * 60000, floorMs)
    }


    // ── Explorer links ─────────────────────────────────────────────────────
    // The base is copied into a setting, so it is validated here rather than
    // trusted: only http(s), no whitespace or quoting, and no trailing slash.
    // Anything else falls back to Banksia instead of reaching the browser.
    function _explorerBase(raw) {
        var s = String(raw || "").trim()
        if (!/^https?:\/\/[^\s"'<>?#]+$/i.test(s)) return "https://banksia.io"
        return s.replace(/\/+$/, "")
    }

    // The account name is already constrained before it gets this far, but the
    // regex is repeated so the helpers can never build a URL from something
    // that was not validated — these strings go straight to the browser.
    function _profileUrl(base, name) {
        var n = String(name || "").trim().toLowerCase()
        if (!/^[a-z][a-z0-9.-]{2,15}$/.test(n)) return ""
        return hd._explorerBase(base) + "/@" + n
    }

    function _witnessUrl(base, name) {
        var n = String(name || "").trim().toLowerCase()
        if (!/^[a-z][a-z0-9.-]{2,15}$/.test(n)) return ""
        return hd._explorerBase(base) + "/witness/" + n
    }

    // RPC URLs are settings too. Only http(s), no whitespace or quoting, and a
    // trailing slash is stripped so the two configured nodes compare cleanly.
    function _rpcUrl(raw, fallback) {
        var s = String(raw || "").trim()
        if (!/^https?:\/\/[^\s"'<>]+$/i.test(s)) return fallback
        return s.replace(/\/+$/, "")
    }

    readonly property string rpcPrimary: hd._rpcUrl(hd.rpcUrl, "https://api.hive.blog")
    readonly property string rpcSecondary: hd._rpcUrl(hd.rpcFallback, "")
    readonly property bool usingFallback: hd.activeRpc !== "" && hd.activeRpc !== hd.rpcPrimary

    // A short host label for the footer link, so a custom explorer does not
    // keep advertising Banksia. Falls back to the Banksia name with the base.
    function _explorerName(base) {
        var m = String(hd._explorerBase(base)).match(/^https?:\/\/([^\/:]+)/i)
        return m ? m[1].replace(/^www\./i, "") : "banksia.io"
    }

    // Blocks are three seconds on Hive. head_block_number and the witness's
    // last_confirmed_block_num come from the same poll, so their difference is
    // exactly how long ago they signed, without trusting the local clock.
    function _blocksSince(head, last) {
        if (!isFinite(head) || !isFinite(last) || last <= 0 || head < last) return 0
        return Math.round(head - last)
    }

    // Hive schedules the top max_voted_witnesses as elected consensus
    // witnesses; the 21st slot is a standby chosen per round, so it cannot be
    // inferred from rank. Everyone below the top 20 is a backup.
    function _witnessRole(rank, maxVoted) {
        if (!(rank > 0)) return ""
        var voted = maxVoted > 0 ? maxVoted : 20
        return rank <= voted ? "elected" : "backup"
    }

    // hbd_interest_rate is basis points (10000 = 100%), so 800 is 8.00% APR.
    function _apr(basisPoints) {
        var bp = hd._num(basisPoints)
        return bp > 0 ? bp / 100 : 0
    }

    // Settings can arrive as a bool or a string depending on how they were
    // written, and "false" is truthy in JavaScript. Normalise here.
    function _flag(v) {
        return v === true || v === 1 || v === "true" || v === "1"
    }

    function _notify(summary, body) {
        if (!hd.notificationsEnabled) return
        Quickshell.execDetached(["dms", "notify", "-a", "HIVE Witness",
                                 "-u", "normal", summary, body])
    }

    // Compare against the previous successful poll. The baseline is always
    // updated, even when the matching alert is disabled, so turning alerts on
    // cannot fire for a change that happened while they were off.
    function _trackMissed() {
        if (!hd.isWitness) { hd._prevMissed = -1; return }
        var missed = hd.missedBlocks
        if (hd._prevMissed >= 0 && missed > hd._prevMissed) {
            var delta = missed - hd._prevMissed
            if (hd.notifyMissed) {
                var rank = hd.rank > 0 ? " · rank #" + hd.rank : ""
                hd._notify("HIVE witness missed " + delta + " block"
                           + (delta === 1 ? "" : "s"),
                           "@" + hd.accountName + " missed " + delta + " block"
                           + (delta === 1 ? "" : "s") + " (total "
                           + hd.fmt(missed) + ")" + rank)
            }
        }
        hd._prevMissed = missed
    }

    function _trackRank() {
        if (!hd.isWitness || hd.rank <= 0) return
        if (hd._prevRank > 0 && hd.rank !== hd._prevRank) {
            var cooling = hd.alertCooldown > 0 && hd._lastRankNotify > 0
                && Date.now() - hd._lastRankNotify < hd.alertCooldown * 60000
            if (hd.notifyRank && !cooling) {
                hd._notify("HIVE witness rank changed",
                           "@" + hd.accountName + " moved from #" + hd._prevRank
                           + " to #" + hd.rank)
                hd._lastRankNotify = Date.now()
            }
        }
        hd._prevRank = hd.rank
    }

    // A different account is a different history; start its baseline clean.
    function _resetTrackers() {
        hd._prevMissed = -1
        hd._prevRank = -1
        hd._lastRankNotify = 0
        hd._alertStateLoaded = false
    }

    // Baselines are per account so a switch back does not compare two histories.
    function _stateKey(name) {
        return name + ":" + hd.accountName
    }

    // Restore the previous session's baselines once the host has handed us a
    // service. If the host is late, _alertStateLoaded stays false and the next
    // poll tries again.
    function _loadAlertState() {
        if (hd._alertStateLoaded) return
        if (!hd.notificationsEnabled || !hd.hostService || !hd.hostPluginId) return
        if (!hd.hostService.loadPluginState) return
        hd._alertStateLoaded = true

        var missed = parseInt(hd.hostService.loadPluginState(
            hd.hostPluginId, hd._stateKey("lastMissed"), -1), 10)
        var rank = parseInt(hd.hostService.loadPluginState(
            hd.hostPluginId, hd._stateKey("lastRank"), -1), 10)
        if (isFinite(missed) && missed >= 0) hd._prevMissed = missed
        if (isFinite(rank) && rank > 0) hd._prevRank = rank
    }

    function _saveAlertState() {
        if (!hd.notificationsEnabled || !hd.hostService || !hd.hostPluginId) return
        if (!hd.hostService.savePluginState) return
        if (hd._prevMissed >= 0)
            hd.hostService.savePluginState(hd.hostPluginId,
                hd._stateKey("lastMissed"), hd._prevMissed)
        if (hd._prevRank > 0)
            hd.hostService.savePluginState(hd.hostPluginId,
                hd._stateKey("lastRank"), hd._prevRank)
    }

    // ── Shared polling ──────────────────────────────────────────────────────
    // The daemon owns the fetch and publishes one snapshot through a plugin
    // global var. The bar and desktop apply it instead of polling themselves.
    function _snapshot() {
        return {
            witness: hd.witness,
            acc: hd.acc,
            gp: hd.gp,
            ticker: hd.ticker,
            schedule: hd.schedule,
            witnessCount: hd.witnessCount,
            rank: hd.rank,
            updated: hd.updated,
            nodeUpdated: hd.nodeUpdated,
            activeRpc: hd.activeRpc,
            errorText: hd.errorText,
            cgRaw: hd.cgRaw,
            cgUpdated: hd.cgUpdated,
            marketError: hd.marketError,
            usdRate: hd.usdRate,
            fxError: hd.fxError,
            loading: hd.loading,
            cgLoading: hd.cgLoading,
            fxLoading: hd.fxLoading
        }
    }

    function _publishNow() {
        if (!hd.poller) return
        PluginService.setGlobalVar(hd.shareNamespace, "snapshot", hd._snapshot())
    }

    // State changes arrive in bursts (a batch parse touches many properties), so
    // coalesce them into one global-var write.
    function _queuePublish() {
        if (!hd.poller) return
        publishTimer.restart()
    }

    function _applyShared() {
        if (hd.poller) return
        var s = PluginService.getGlobalVar(hd.shareNamespace, "snapshot", null)
        if (!s || typeof s !== "object") return

        hd.witness = s.witness !== undefined ? s.witness : null
        hd.acc = s.acc !== undefined ? s.acc : ({})
        hd.gp = s.gp !== undefined ? s.gp : ({})
        hd.ticker = s.ticker !== undefined ? s.ticker : ({})
        hd.schedule = s.schedule !== undefined ? s.schedule : ({})
        hd.witnessCount = s.witnessCount !== undefined ? s.witnessCount : 0
        hd.rank = s.rank !== undefined ? s.rank : -1
        hd.updated = s.updated !== undefined ? s.updated : ""
        hd.nodeUpdated = s.nodeUpdated !== undefined ? s.nodeUpdated : 0
        hd.activeRpc = s.activeRpc !== undefined ? s.activeRpc : ""
        hd.errorText = s.errorText !== undefined ? s.errorText : ""
        hd.cgRaw = s.cgRaw !== undefined ? s.cgRaw : ({})
        hd.cgUpdated = s.cgUpdated !== undefined ? s.cgUpdated : 0
        hd.marketError = s.marketError !== undefined ? s.marketError : ""
        hd.usdRate = s.usdRate !== undefined ? s.usdRate : 0
        hd.fxError = s.fxError !== undefined ? s.fxError : ""
        hd.loading = s.loading === true
        hd.cgLoading = s.cgLoading === true
        hd.fxLoading = s.fxLoading === true
    }

    // A consumer cannot fetch, so its refresh button asks the daemon to. The
    // tick is a counter so repeated clicks are distinct global-var changes.
    function requestRefresh() {
        if (hd.poller) { hd.refreshAll(); return }
        var tick = PluginService.getGlobalVar(hd.shareNamespace, "refreshTick", 0)
        PluginService.setGlobalVar(hd.shareNamespace, "refreshTick", tick + 1)
    }

    // The bar pill text, independent of which host renders it. Living here
    // rather than in Widget.qml means both pills and the tests read one rule.
    function barParts(mode) {
        var m = String(mode || "rank_votes").trim().toLowerCase()
        if (hd.accountName === "") return ["set account"]
        if (!hd.hasAccount && hd.errorText !== "") return ["···"]

        // A non-witness has no rank or votes, but still has a portfolio. The
        // value modes used to be ignored and the pill always fell back to the
        // account name, which made "Value only" do nothing for those accounts.
        if (!hd.isWitness) {
            if (m === "value" || m === "rank_value")
                return [hd.valueCompact !== "" ? hd.valueCompact : hd.accountName]
            return [hd.accountName]
        }

        var rank = hd.rankText
        switch (m) {
        case "rank":       return [rank]
        case "value":      return [hd.valueCompact !== "" ? hd.valueCompact : rank]
        // The value row is only worth showing once a price is known; dropping to
        // a bare rank beats showing a lone "—" where a number was expected.
        case "rank_value": return hd.valueCompact !== ""
            ? [rank, hd.valueCompact] : [rank]
        default:           return [rank, hd.compact(hd.votesHp)]
        }
    }

    // "2hrs 30mins", "45mins", "19hrs 1min", "3ds 4hrs"
    function countdown(ms) {
        if (!isFinite(ms) || ms <= 0) return "now"
        var s = Math.floor(ms / 1000)
        var d = Math.floor(s / 86400)
        var h = Math.floor((s % 86400) / 3600)
        var m = Math.floor((s % 3600) / 60)
        if (d > 0) return d + (d === 1 ? "d " : "ds ") + h + (h === 1 ? "hr" : "hrs")
        if (h > 0) return h + (h === 1 ? "hr" : "hrs") + (m > 0 ? " " + m + (m === 1 ? "min" : "mins") : "")
        return m + (m === 1 ? "min" : "mins")
    }

    // ── On-chain derived ───────────────────────────────────────────────────
    readonly property bool hasAccount: acc !== null && acc !== undefined && acc !== ({}) && hd.acc.name !== undefined
    readonly property bool isWitness: witness !== null && witness !== undefined && witness.owner !== undefined

    // Hive Power: one VEST is total_vesting_fund_hive / total_vesting_shares HP.
    readonly property real hpPerVest: {
        var tvf = hd._num(gp.total_vesting_fund_hive)
        var tvs = hd._num(gp.total_vesting_shares)
        return (tvs > 0) ? tvf / tvs : 0
    }

    readonly property real witnessVotes: isWitness ? parseInt(witness.votes, 10) : 0
    readonly property real votesHp: witnessVotes / 1e6 * hpPerVest

    readonly property real stakedVest: hasAccount
        ? hd._num(acc.vesting_shares) - hd._num(acc.delegated_vesting_shares) + hd._num(acc.received_vesting_shares)
        : 0
    readonly property real stakeHp: stakedVest * hpPerVest
    readonly property real delegatedHp: hasAccount ? hd._num(acc.delegated_vesting_shares) * hpPerVest : 0
    readonly property real shareOfSupply: {
        var total = hd._num(gp.total_vesting_fund_hive)
        return total > 0 ? votesHp / total * 100 : 0
    }

    readonly property int missedBlocks: isWitness ? (parseInt(witness.total_missed, 10) || 0) : 0

    // ── Witness health ─────────────────────────────────────────────────────
    // The elected limit comes from the schedule itself rather than a hard-coded
    // 20 that could drift with a protocol change.
    readonly property int maxVotedWitnesses: hd._num(schedule.max_voted_witnesses) || 20
    readonly property string witnessRole: hd.isWitness
        ? hd._witnessRole(hd.rank, hd.maxVotedWitnesses) : ""
    readonly property bool electedWitness: hd.witnessRole === "elected"

    readonly property real headBlockNumber: hd._num(gp.head_block_number)
    readonly property real lastBlockNumber: isWitness
        ? (parseInt(witness.last_confirmed_block_num, 10) || 0) : 0
    readonly property int blocksSinceLastBlock: isWitness
        ? hd._blocksSince(hd.headBlockNumber, hd.lastBlockNumber) : 0
    readonly property string lastBlockText: isWitness && hd.lastBlockNumber > 0
        ? hd.ago(hd.blocksSinceLastBlock * 3000) : ""
    // Elected witnesses sign once per 21-block round (~63s). Allow two full
    // rounds before flagging: a single sample taken just before their next turn
    // can legitimately exceed one round, so >21 would cry wolf. Backups go long
    // stretches between blocks by design and are never flagged.
    readonly property bool lastBlockLate: hd.electedWitness && hd.blocksSinceLastBlock > 42

    // HBD savings APR, straight from the chain. The rate is witness consensus
    // (hbd_interest_rate in basis points), and only applies to HBD in savings.
    readonly property real hbdApr: hd._apr(gp.hbd_interest_rate)

    readonly property real hiveBalance: hasAccount ? hd._num(acc.balance) : 0
    readonly property real hbdBalance:  hasAccount ? hd._num(acc.hbd_balance) : 0
    readonly property real hiveSavings: hasAccount ? hd._num(acc.savings_balance) : 0
    readonly property real hbdSavings:  hasAccount ? hd._num(acc.savings_hbd_balance) : 0

    // ── Market data (CoinGecko in USD, falling back to the node's HBD ticker) ─
    readonly property var cgPrices: (cgRaw && cgRaw.prices) ? cgRaw.prices : []
    readonly property bool cgHave: hd.cgPrices.length >= 2
    readonly property real cgPrice: hd.cgHave ? hd._num(hd.cgPrices[hd.cgPrices.length - 1][1]) : 0
    readonly property real cgPrice7d: hd.cgHave ? hd._num(hd.cgPrices[0][1]) : 0

    readonly property real nodePrice: hd._num(ticker.latest)
    readonly property real nodeMove24h: hd._num(ticker.percent_change)

    // Off-chain wins when present; the node keeps us honest if it is missing.
    readonly property bool offChain: hd.cgPrice > 0

    // Both sources are quoted in USD — the node's ticker is HBD, which is a
    // dollar — so the display currency is applied once, here.
    readonly property real priceUsd: hd.offChain ? hd.cgPrice : hd.nodePrice
    readonly property real price: hd.priceUsd * hd.fxRate

    readonly property string priceLabel: hd.offChain ? "coingecko" : "node ticker"

    // Both are ratios of the same series, so the display currency cancels out and
    // neither needs converting. change7d is the plain move across the window.
    readonly property real change7d: hd.cgPrice7d > 0
        ? (hd.cgPrice - hd.cgPrice7d) / hd.cgPrice7d * 100 : 0

    // Real 24h move off the same series, so price and change never come from
    // different providers. Falls back to the node's own percent_change.
    readonly property real change24h: {
        if (!hd.cgHave) return hd.nodeMove24h
        var target = hd._now - 86400000
        var pts = hd.cgPrices
        var best = 0
        for (var i = 0; i < pts.length; i++) {
            if (hd._num(pts[i][0]) <= target) best = i
        }
        var then = hd._num(pts[best][1])
        return then > 0 ? (hd.cgPrice - then) / then * 100 : hd.nodeMove24h
    }

    // 7d series, stride-sampled down to something a sparkline can draw cheaply.
    readonly property var spark: hd._series(hd.cgPrices, 60)

    function _series(points, target) {
        var out = []
        if (!points || points.length === 0) return out
        var n = Math.min(target, points.length)
        if (n === 1) { out.push(hd._num(points[0][1])); return out }
        // Include both ends: sampling on a plain stride skips the newest point
        // whenever the length is not a multiple of the target, which left the
        // chart ending at a price the header had already moved past.
        for (var i = 0; i < n; i++) {
            var k = Math.round(i * (points.length - 1) / (n - 1))
            out.push(hd._num(points[k][1]))
        }
        return out
    }

    // ── Portfolio value ────────────────────────────────────────────────────
    // Hive Power is backed by an equal amount of HIVE in the vesting pool, so
    // stakeHp is already denominated in HIVE and prices like cash.
    readonly property real hiveSide: hasAccount
        ? hiveBalance + hiveSavings + hd._num(acc.reward_hive_balance)
          + hd._num(acc.vesting_balance) + stakeHp
        : 0
    readonly property real hbdSide: hasAccount
        ? hbdBalance + hbdSavings + hd._num(acc.reward_hbd_balance)
        : 0

    // HBD is pegged to the dollar, so it is only already-displayed in USD. In any
    // other currency it has to be converted like everything else, or the holding
    // would be quietly read as the wrong number by the whole exchange rate.
    readonly property real totalValue: hiveSide * price + hbdSide * fxRate

    // 24h value move, weighted by exposure: the HIVE side re-prices at the
    // 24h move, the HBD side does not move at all. Both the percentage and the
    // absolute figure come from the same before/after pair.
    readonly property real valueBefore24h: {
        if (hiveSide <= 0 || price <= 0) return 0
        var denom = 1 + change24h / 100
        if (denom <= 0) return totalValue
        return hiveSide * (price / denom) + hbdSide * fxRate
    }
    readonly property real valueMove24hAbs: (hiveSide > 0 && price > 0)
        ? totalValue - valueBefore24h : 0
    readonly property real valueMove24h: valueBefore24h > 0
        ? (totalValue - valueBefore24h) / valueBefore24h * 100 : 0
    readonly property bool valueValid: price > 0 && totalValue > 0

    // Compact cash, for the bar pill: the pill is short on width, so a full
    // money() string ("A$8,028.00") is too much to sit next to a rank. Uses the
    // same K/M/B ladder as compact(), and keeps money()'s two decimals below 1000,
    // where abbreviating would lose more than it saves.
    readonly property string valueCompact: !hd.valueValid ? ""
        : (hd.totalValue >= 1000 ? hd.curSymbol + hd.compact(hd.totalValue)
                                 : hd.money(hd.totalValue))

    // ── Powerdown ──────────────────────────────────────────────────────────
    // to_withdraw / withdrawn are integer VESTS scaled by 1e6, while
    // vesting_withdraw_rate arrives with decimals and a " VESTS" suffix.
    readonly property real powerdownVest: hasAccount ? (parseInt(acc.to_withdraw, 10) - parseInt(acc.withdrawn, 10)) / 1e6 : 0
    readonly property real powerdownRate: hasAccount ? hd._num(acc.vesting_withdraw_rate) : 0
    readonly property real powerdownWeeks: powerdownRate > 0 ? powerdownVest / powerdownRate : 0
    readonly property bool poweringDown: powerdownVest > 0 && powerdownRate > 0

    // Hive drips once a week at exactly vesting_withdraw_rate, so the rate *is*
    // what lands next cycle. The remaining powerdown (powerdownVest) is the
    // same figure multiplied out over every cycle still to come, which is not
    // what anyone wants to read next to a countdown to the next drip.
    readonly property real nextCycleHp: powerdownRate * hpPerVest
    readonly property real nextCycleFiat: nextCycleHp * price

    // to_withdraw is the whole schedule, so dividing it by the rate gives the
    // cycles originally queued up; the remainder is what is left to run.
    readonly property int cyclesLeft: powerdownRate > 0 ? Math.ceil(powerdownWeeks) : 0
    readonly property int cyclesTotal: hasAccount && powerdownRate > 0
        ? Math.ceil(parseInt(acc.to_withdraw, 10) / 1e6 / powerdownRate) : 0

    readonly property real powerdownFiat: nextCycleFiat
    readonly property real nextWithdrawalMs: hasAccount ? hd._utcMs(acc.next_vesting_withdrawal) : 0
    readonly property real msToNext: nextWithdrawalMs - _now

    // The last drip is (cyclesLeft - 1) weekly intervals after the next one.
    readonly property real powerdownEndMs: {
        if (!hd.poweringDown || hd.nextWithdrawalMs <= 0) return 0
        var cycles = Math.max(1, hd.cyclesLeft)
        return hd.nextWithdrawalMs + (cycles - 1) * 7 * 86400000
    }
    readonly property string powerdownEndText: hd._shortDate(hd.powerdownEndMs)

    readonly property real chainTimeMs: hd._utcMs(gp.time)

    // A block time is only interesting as an age; the full ISO string ate most
    // of the footer line.
    readonly property string chainAge: hd.chainTimeMs > 0 && hd._now > 0
        ? hd.ago(hd._now - hd.chainTimeMs) : ""

    readonly property string nodeAge: hd.nodeUpdated > 0 && hd._now > 0
        ? hd.ago(hd._now - hd.nodeUpdated) : ""
    readonly property string marketAge: hd.cgUpdated > 0 && hd._now > 0
        ? hd.ago(hd._now - hd.cgUpdated) : ""

    // Two windows, with a floor so a short clock is not jumpy. The footer turns
    // warning-coloured when either source is past this.
    readonly property bool nodeStale: hd.nodeUpdated > 0 && hd._now > 0
        && hd._stale(hd._now - hd.nodeUpdated, hd.refreshMinutes, 15 * 60000)
    readonly property bool marketStale: hd.cgUpdated > 0 && hd._now > 0
        && hd._stale(hd._now - hd.cgUpdated, hd.cgMinutes, 30 * 60000)

    // Stable, validated destinations for the panel's links. Empty when there is
    // no valid account, so a click can never open a half-built URL.
    readonly property string profileUrl: hd._profileUrl(hd.explorerBase, hd.accountName)
    readonly property string witnessUrl: hd._witnessUrl(hd.explorerBase, hd.accountName)
    readonly property string explorerName: hd._explorerName(hd.explorerBase)

    readonly property string rankText: rank > 0 ? "#" + rank : "—"

    // The amount landing in the next cycle, priced off-chain. The HIVE figure is
    // chain truth and stands alone; the cash half is dropped rather than shown
    // as zero while the rate is missing.
    readonly property string powerdownAmount: {
        if (!hd.poweringDown) return ""
        var hive = hd.hive(hd.nextCycleHp) + " HIVE"
        return hd.nextCycleFiat > 0 ? hive + " (" + hd.money(hd.nextCycleFiat) + ")" : hive
    }

    // "powerdown in 18hrs 46mins · 7/13 left · ends 3 Feb 27"
    readonly property string powerdownWhen: {
        if (!hd.poweringDown) return "none"
        if (hd.nextWithdrawalMs <= 0 || hd.msToNext <= 0)
            return hd.powerdownWeeks.toFixed(1) + " wk left"
                + (hd.powerdownEndText !== "" ? " · ends " + hd.powerdownEndText : "")
        var cyc = hd.cyclesTotal > 0
            ? " · " + hd.cyclesLeft + "/" + hd.cyclesTotal + " left" : ""
        var end = hd.powerdownEndText !== "" ? " · ends " + hd.powerdownEndText : ""
        return "powerdown in " + hd.countdown(hd.msToNext) + cyc + end
    }

    // ── Fetch: Hive JSON-RPC ───────────────────────────────────────────────
    function refreshAll() {
        if (!hd.poller) return
        hd.refresh()
        // CoinGecko's keyless endpoint is rate limited, so a manual refresh
        // should not be able to burn the budget by being clicked repeatedly.
        // One minute is short enough to feel live and long enough to be polite.
        // The FX rate rides the market clock, as it does on the background timer.
        if (hd.cgAsked === 0 || Date.now() - hd.cgAsked > 60000) {
            hd.cgRefresh()
            hd.fxRefresh()
        }
    }

    function refresh() {
        if (!hd.poller) return
        if (loading) return
        var acct = hd.accountName
        if (acct === "") { errorText = "No account set"; return }
        // Hive names are 3-16 lowercase characters and start with a letter.
        // Validate before the name reaches a JSON payload or a URL.
        if (!/^[a-z][a-z0-9.-]{2,15}$/.test(acct)) {
            errorText = "Invalid account name"
            return
        }
        loading = true
        errorText = ""
        hd._rpcAttempt = 0
        proc.url = hd.rpcPrimary
        proc.payload = _batch()
        proc.running = true
    }

    // One retry, never a loop. If the fallback is unset, identical to the
    // primary, or already spent, the original failure stands.
    function _tryFallback() {
        if (hd._rpcAttempt !== 0) return false
        if (hd.rpcSecondary === "" || hd.rpcSecondary === hd.rpcPrimary) return false
        hd._rpcAttempt = 1
        hd.errorText = ""
        hd.loading = true
        proc.url = hd.rpcSecondary
        proc.payload = hd._batch()
        proc.buffer = ""
        proc.running = true
        return true
    }

    function _safe(name) {
        return String(name || "").replace(/["\\]/g, "")
    }

    function _batch() {
        var n = hd._safe(hd.accountName)
        return '[{"jsonrpc":"2.0","method":"get_witness_by_account","params":["' + n + '"],"id":1},'
             + '{"jsonrpc":"2.0","method":"get_accounts","params":[["' + n + '"]],"id":2},'
             + '{"jsonrpc":"2.0","method":"get_dynamic_global_properties","params":[],"id":3},'
             + '{"jsonrpc":"2.0","method":"get_witness_count","params":[],"id":4},'
             + '{"jsonrpc":"2.0","method":"get_witnesses_by_vote","params":["",' + hd.rankWindow + '],"id":5},'
             + '{"jsonrpc":"2.0","method":"get_ticker","params":[],"id":6},'
             + '{"jsonrpc":"2.0","method":"get_witness_schedule","params":[],"id":7}]'
    }

    function _parse(raw) {
        if (!raw || raw.trim() === "") { errorText = "Empty response"; return }

        var j
        try { j = JSON.parse(raw) }
        catch (e) { errorText = "Bad JSON from node"; return }
        if (!Array.isArray(j)) j = [j]

        var byId = {}
        for (var i = 0; i < j.length; i++) {
            if (j[i] && j[i].id !== undefined) byId[j[i].id] = j[i]
        }

        for (var k in byId) {
            if (byId[k].error) {
                // The schedule only enriches the witness role. If a node does
                // not serve it, keep the rank and health rows rather than
                // throwing the whole poll away.
                if (String(k) === "7") continue
                errorText = "RPC " + k + ": " + String(byId[k].error.message || byId[k].error).slice(0, 60)
                return
            }
        }

        var wl = byId[5] && byId[5].result
        hd.witness = (byId[1] && byId[1].result) ? byId[1].result : null
        hd.acc = (byId[2] && byId[2].result && byId[2].result.length) ? byId[2].result[0] : ({})
        hd.gp = (byId[3] && byId[3].result) ? byId[3].result : ({})
        hd.witnessCount = (byId[4] && byId[4].result) ? byId[4].result : 0
        hd.ticker = (byId[6] && byId[6].result) ? byId[6].result : ({})
        hd.schedule = (byId[7] && byId[7].result) ? byId[7].result : ({})

        if (!hd.hasAccount) { errorText = "No such account"; return }
        if (hd._num(hd.gp.total_vesting_shares) <= 0) { errorText = "Node sent no globals"; return }

        // Rank from the window we already fetched; widen by search if absent.
        hd.rank = -1
        if (Array.isArray(wl)) {
            for (var x = 0; x < wl.length; x++) {
                if (wl[x].owner === hd.accountName) { hd.rank = x + 1; break }
            }
        }
        var now = Date.now()
        hd.updated = hd._stamp(now)
        hd.nodeUpdated = now
        hd.activeRpc = proc.url

        // Missed blocks are known from this response; rank may still be filled
        // in by the binary search, which tracks it separately on arrival.
        if (hd.isWitness) {
            hd._loadAlertState()
            hd._trackMissed()
            hd._trackRank()
            hd._saveAlertState()
        } else {
            hd._resetTrackers()
        }

        if (hd.rank < 0 && hd.isWitness) hd._startSearch()
    }

    // Binary search the vote-ordered witness list when the account missed
    // the first window. One witness per request, bounded to 20 steps.
    function _startSearch() {
        hd._lo = -1
        hd._hi = hd.witnessCount
        hd._steps = 0
        hd._step()
    }

    function _step() {
        if (!hd.isWitness || hd._steps >= 20) return
        var mid = Math.floor((hd._lo + hd._hi) / 2)
        if (mid < 0 || mid >= hd.witnessCount) return
        hd._steps++
        rankProc.url = hd.activeRpc !== "" ? hd.activeRpc : hd.rpcPrimary
        rankProc.index = mid
        rankProc.running = true
    }

    function _compare(code) {
        var raw = rankProc.buffer
        rankProc.buffer = ""
        if (code !== 0 || hd._steps >= 20) return

        var w = null
        try {
            var j = JSON.parse(raw)
            var arr = Array.isArray(j) ? j[0].result : (j && j.result)
            if (Array.isArray(arr) && arr.length) w = arr[0]
        } catch (e) { return }

        if (!w) { if (hd._hi - hd._lo <= 1) hd.rank = -2; return }

        if (w.owner === hd.accountName) {
            hd.rank = rankProc.index + 1
            hd._trackRank()
            hd._saveAlertState()
            return
        }
        if (parseInt(w.votes, 10) > hd.witnessVotes) hd._lo = rankProc.index
        else hd._hi = rankProc.index

        if (hd._hi - hd._lo <= 1) { hd.rank = -2; return }
        hd._step()
    }

    // ── Fetch: CoinGecko ───────────────────────────────────────────────────
    function cgRefresh() {
        if (!hd.poller) return
        if (cgLoading) return
        hd.cgAsked = Date.now()
        cgLoading = true
        cgProc.key = hd._apiKey()
        cgProc.running = true
    }

    // Keys are pasted by hand, so keep them to the characters a key can hold
    // and keep them out of the URL.
    function _apiKey() {
        return String(hd.cgApiKey || "").trim().replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64)
    }

    function _cgParse(code) {
        hd.cgLoading = false
        var raw = cgProc.buffer
        cgProc.buffer = ""

        if (code !== 0) { hd.marketError = "curl " + code; return }

        var j
        try { j = JSON.parse(raw) }
        catch (e) { hd.marketError = "bad json"; return }

        // Rate limits and bad keys come back as 200 with a status object.
        if (!j || !j.prices || !j.prices.length) {
            hd.marketError = (j && j.status && j.status.error_message)
                ? String(j.status.error_message).slice(0, 48) : "no prices"
            return
        }

        hd.marketError = ""
        hd.cgRaw = j
        hd.cgUpdated = Date.now()
    }

    // ── Fetch: FX rate ──────────────────────────────────────────────────────
    // A dedicated FX rate, not a cross rate through HIVE. Hive is not quoted in
    // most of these currencies, so deriving AUD by dividing HIVE/AUD by HIVE/USD
    // leans on CoinGecko quoting a pair that need not exist — and when it does
    // not, the whole card loses its money rows. FX is a different question from
    // the price and is answered by a source that actually deals in it.
    function fxRefresh() {
        if (!hd.poller) return
        // curCode is read directly rather than through needsRate: in a change
        // handler the derived binding can still hold the previous value, which
        // silently skipped the fetch entirely.
        if (hd.curCode === "usd") return
        if (fxLoading) return
        hd.fxAsked = hd.curCode
        fxLoading = true
        hd.fxAltTried = false
        // Pinned to a plain property, not read from curCode by the command
        // binding: that binding is evaluated a turn *after* the value changes, so
        // the launch carried the previous symbol and asked for base=USD against
        // symbols=USD, which the provider rejects as a bad currency pair.
        fxProc.symbol = hd.curCode.toUpperCase()
        fxProc.running = true
    }

    // Both providers answer with a top-level "rates" object keyed by currency
    // code, both quoted per 1 USD, so one parser reads either.
    function _fxRate(raw, code) {
        if (code !== 0) return null
        var j
        try { j = JSON.parse(raw) } catch (e) { return null }
        if (!j || !j.rates) return null
        var v = hd._num(j.rates[String(hd.fxAsked).toUpperCase()])
        return v > 0 ? v : null
    }

    function _fxParse(code) {
        var asked = hd.fxAsked
        hd.fxLoading = false
        var raw = fxProc.buffer
        fxProc.buffer = ""

        // The setting moved while this was in flight, so the answer prices the
        // wrong currency. Throw it away and ask again.
        if (asked !== hd.curCode) { hd.fxRefresh(); return }

        var rate = hd._fxRate(raw, code)

        // Primary gave us nothing usable, for any reason: it failed, or it
        // answered with something that is not a rate in this currency. Hand over
        // to the fallback rather than giving up, so one provider having a bad day
        // does not blank the card.
        if (rate === null && !hd.fxAltTried) {
            hd.fxAltTried = true
            hd.fxLoading = true
            fxAltProc.running = true
            return
        }

        if (rate === null) { hd.fxError = "no rate"; return }

        hd.fxError = ""
        hd.usdRate = rate
    }

    function _fxAltParse(code) {
        var asked = hd.fxAsked
        hd.fxLoading = false
        var raw = fxAltProc.buffer
        fxAltProc.buffer = ""

        if (asked !== hd.curCode) { hd.fxRefresh(); return }

        var rate = hd._fxRate(raw, code)
        if (rate === null) { hd.fxError = "no rate"; return }

        hd.fxError = ""
        hd.usdRate = rate
    }

    Process {
        id: proc

        property string url: ""
        property string payload: ""
        property string buffer: ""

        stdout: StdioCollector {
            onStreamFinished: proc.buffer = text
        }

        stderr: SplitParser {
            onRead: line => {
                // A stderr line is surfaced directly in the card, so keep it to
                // something that fits rather than letting curl paste a page.
                if (line && line.trim() !== "") hd.errorText = line.trim().slice(0, 80)
            }
        }

        onExited: code => {
            if (code === 0) {
                // A successful curl can still carry an RPC or JSON error. Clear
                // the stderr slot first; _parse fills it if this response is bad.
                hd.errorText = ""
                hd._parse(proc.buffer)
                if (hd.errorText === "") {
                    hd.loading = false
                    proc.buffer = ""
                    return
                }
                if (hd._tryFallback()) { proc.buffer = ""; return }
                hd.loading = false
                proc.buffer = ""
                return
            }

            var reason = hd.errorText !== "" ? hd.errorText : "curl exited " + code
            if (hd._tryFallback()) { proc.buffer = ""; return }
            hd.errorText = hd._rpcAttempt === 1 ? "fallback: " + reason : reason
            hd.loading = false
            proc.buffer = ""
        }

        command: ["curl", "-s", "--max-time", "25", "-X", "POST",
                  "-H", "Content-Type: application/json",
                  "-H", "User-Agent: " + hd.userAgent,
                  proc.url, "--data-binary", proc.payload]
    }

    Process {
        id: rankProc

        property string url: ""
        property int index: 0
        property string buffer: ""

        stdout: StdioCollector {
            onStreamFinished: rankProc.buffer = text
        }

        stderr: SplitParser {
            onRead: line => {}
        }

        onExited: code => hd._compare(code)

        command: ["curl", "-s", "--max-time", "15", "-X", "POST",
                  "-H", "Content-Type: application/json",
                  "-H", "User-Agent: " + hd.userAgent,
                  rankProc.url, "--data-binary",
                  '[{"jsonrpc":"2.0","method":"get_witnesses_by_vote","params":["' + rankProc.index + '",1],"id":9}]']
    }

    Process {
        id: cgProc

        property string buffer: ""
        // Set by cgRefresh() immediately before launch.
        property string key: ""

        stdout: StdioCollector {
            onStreamFinished: cgProc.buffer = text
        }

        stderr: SplitParser {
            onRead: line => {}
        }

        onExited: code => hd._cgParse(code)

        // The key is read from the key property that cgRefresh() pins at launch, not
        // from cgApiKey directly: this binding is evaluated a turn after a
        // settings change, which would send the request with the previous key.
        command: {
            var args = ["curl", "-s", "--max-time", "20",
                        "-H", "Accept: application/json",
                        "-H", "User-Agent: " + hd.userAgent]
            if (cgProc.key !== "") args.push("-H", "x-cg-demo-api-key: " + cgProc.key)
            args.push("https://api.coingecko.com/api/v3/coins/hive/market_chart?vs_currency=usd&days=7")
            return args
        }
    }

    Process {
        id: fxProc

        property string buffer: ""
        // Set by fxRefresh immediately before launch. See the note there.
        property string symbol: ""

        stdout: StdioCollector {
            onStreamFinished: fxProc.buffer = text
        }

        stderr: SplitParser {
            onRead: line => {}
        }

        onExited: code => hd._fxParse(code)

        // ECB reference rates via frankfurter.dev: free, no key, and it quotes
        // fiat pairs directly rather than crossing through a crypto asset.
        command: ["curl", "-s", "--max-time", "20",
                  "-H", "Accept: application/json",
                  "-H", "User-Agent: " + hd.userAgent,
                  "https://api.frankfurter.dev/v1/latest?base=USD&symbols=" + fxProc.symbol]
    }

    // Second FX source, tried only when the first one fails.
    Process {
        id: fxAltProc

        property string buffer: ""

        stdout: StdioCollector {
            onStreamFinished: fxAltProc.buffer = text
        }

        stderr: SplitParser {
            onRead: line => {}
        }

        onExited: code => hd._fxAltParse(code)

        command: ["curl", "-s", "--max-time", "20",
                  "-H", "Accept: application/json",
                  "-H", "User-Agent: " + hd.userAgent,
                  "https://open.er-api.com/v6/latest/USD"]
    }

    Timer {
        interval: Math.max(300000, hd.refreshMinutes * 60000)
        repeat: true
        running: hd.poller
        onTriggered: hd.refresh()
    }

    // CoinGecko is rate limited on the keyless public endpoint, so it polls on
    // its own slower clock rather than riding along with the node refresh. The
    // rate rides the same clock on purpose: it is applied to the price, so the
    // two should never be quoted from different moments.
    Timer {
        interval: Math.max(600000, hd.cgMinutes * 60000)
        repeat: true
        running: hd.poller
        onTriggered: {
            hd.cgRefresh()
            hd.fxRefresh()
        }
    }

    Timer {
        id: debounce
        interval: 800
        repeat: false
        onTriggered: hd.refresh()
    }

    // A key is only useful to the next market poll, which could be up to three
    // hours away. Ask for a fresh one soon after the setting changes instead.
    Timer {
        id: cgDebounce
        interval: 800
        repeat: false
        onTriggered: hd.cgRefresh()
    }

    // Keeps the powerdown countdown live between chain polls.
    Timer {
        interval: 30000
        repeat: true
        running: true
        onTriggered: hd._now = Date.now()
    }

    onAccountChanged: {
        hd._resetTrackers()
        debounce.restart()
    }
    onRpcUrlChanged: debounce.restart()
    onCgApiKeyChanged: cgDebounce.restart()

    // The series stays in USD whatever the display currency is, so a currency
    // change is an FX fetch and nothing else — no need to re-pull 169 points.
    onCurCodeChanged: {
        if (!hd.poller) return
        // A rate from the previous currency is worse than no rate at all, so it
        // goes; a failed poll leaves the rate alone.
        hd.usdRate = 0
        hd.fxError = ""
        // Deliberately not hd.needsRate: inside this handler that derived
        // binding can still hold the *previous* currency's answer, which made
        // the fetch silently skip itself on the desktop card.
        hd.fxAltTried = false
        if (hd.curCode !== "usd") hd.fxRefresh()
        else {
            fxProc.running = false
            fxAltProc.running = false
        }
    }

    // One debounced write per burst of state changes. Consumers ignore these
    // handlers, so applying a snapshot cannot echo back into the global var.
    Timer {
        id: publishTimer
        interval: 150
        repeat: false
        onTriggered: hd._publishNow()
    }

    Connections {
        target: PluginService

        function onGlobalVarChanged(changedPluginId, varName) {
            if (changedPluginId !== hd.shareNamespace) return
            if (varName === "snapshot" && !hd.poller) hd._applyShared()
            else if (varName === "refreshTick" && hd.poller) hd.refreshAll()
        }
    }

    onWitnessChanged: hd._queuePublish()
    onAccChanged: hd._queuePublish()
    onGpChanged: hd._queuePublish()
    onTickerChanged: hd._queuePublish()
    onScheduleChanged: hd._queuePublish()
    onWitnessCountChanged: hd._queuePublish()
    onRankChanged: hd._queuePublish()
    onUpdatedChanged: hd._queuePublish()
    onNodeUpdatedChanged: hd._queuePublish()
    onActiveRpcChanged: hd._queuePublish()
    onErrorTextChanged: hd._queuePublish()
    onCgRawChanged: hd._queuePublish()
    onCgUpdatedChanged: hd._queuePublish()
    onMarketErrorChanged: hd._queuePublish()
    onUsdRateChanged: hd._queuePublish()
    onFxErrorChanged: hd._queuePublish()
    onLoadingChanged: hd._queuePublish()
    onCgLoadingChanged: hd._queuePublish()
    onFxLoadingChanged: hd._queuePublish()

    Component.onCompleted: {
        hd._now = Date.now()
        if (hd.poller) hd.refreshAll()
        else hd._applyShared()
    }
}
import QtQuick
import Quickshell.Io
import qs.Modules.Plugins
import "./Logic"

// Daemon.qml — the single owner of polling, alerts and the shared snapshot.
//
// DMS instantiates this once per enabled plugin, independent of how many bars
// or desktop cards exist. The bar and desktop are readers: HiveLogic publishes
// a snapshot through a plugin global var, and their poller:false instances
// apply it. That keeps network requests and notification events single-sourced.

PluginComponent {
    id: daemon

    HiveLogic {
        id: hd
        poller: true

        account: String(daemon.pluginData.account || "").trim().toLowerCase()
        rpcUrl: (daemon.pluginData.rpcUrl || "https://api.hive.blog").trim()
        rpcFallback: (daemon.pluginData.rpcFallback || "").trim()

        refreshMinutes: {
            var n = parseInt(daemon.pluginData.refreshMinutes)
            return isNaN(n) ? 15 : Math.max(5, Math.min(180, n))
        }
        rankWindow: {
            var n = parseInt(daemon.pluginData.rankWindow)
            return isNaN(n) ? 50 : Math.max(10, Math.min(1000, n))
        }
        cgMinutes: {
            var n = parseInt(daemon.pluginData.cgMinutes)
            return isNaN(n) ? 15 : Math.max(10, Math.min(180, n))
        }
        cgApiKey: daemon.pluginData.cgApiKey || ""
        currency: daemon.pluginData.currency || "usd"
        explorerBase: (daemon.pluginData.explorerBase || "https://banksia.io").trim()

        // One daemon means alerts are emitted once, no matter how many surfaces
        // are open.
        notificationsEnabled: true
        notifyMissed: hd._flag(daemon.pluginData.notifyMissed)
        notifyRank: hd._flag(daemon.pluginData.notifyRank)
        alertCooldown: {
            var n = parseInt(daemon.pluginData.alertCooldown)
            return isNaN(n) ? 30 : Math.max(0, Math.min(180, n))
        }

        hostService: daemon.pluginService
        hostPluginId: daemon.pluginId
    }

    // Read-only operational view for debugging from the terminal:
    //   dms ipc call hiveWitness status
    IpcHandler {
        target: "hiveWitness"

        function status(): string {
            return JSON.stringify({
                account: hd.accountName,
                rank: hd.rank,
                role: hd.witnessRole,
                missed: hd.missedBlocks,
                lastBlock: hd.lastBlockText,
                value: hd.valueCompact,
                fallback: hd.usingFallback,
                busy: hd.busy,
                error: hd.errorText,
                updated: hd.updated,
                nodeAge: hd.nodeAge,
                marketAge: hd.marketAge,
                stale: hd.nodeStale || hd.marketStale
            })
        }

        function refresh(): string {
            hd.refreshAll()
            return "REFRESH_TRIGGERED"
        }
    }
}

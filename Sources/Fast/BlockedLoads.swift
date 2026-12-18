import Foundation

/// Loads WebKit stopped on a tab's document: the ad and tracker lists, or
/// the guard on this Mac's and the network's own addresses. WebKit says only
/// that a list stopped a load, so this keeps what it says, for the agents'
/// requests tool (AgentRequests). A Chromium page's are the helper's
/// (ShieldStatus' recent). Cleared with each new document.
@MainActor
struct BlockedLoads {
    struct Load {
        let url: String
        /// shield, or localNetwork.
        let by: String
        let at: Date
    }

    static let most = 200
    private(set) var loads: [Load] = []
    /// Past the most, only counted.
    private(set) var dropped = 0

    mutating func add(_ url: URL, by: String) {
        loads.append(Load(url: String(url.absoluteString.prefix(2048)), by: by, at: Date()))
        if loads.count > Self.most { loads.removeFirst(); dropped += 1 }
    }

    mutating func reset() {
        loads = []
        dropped = 0
    }
}

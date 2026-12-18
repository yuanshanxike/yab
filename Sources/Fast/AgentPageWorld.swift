import Foundation
import WebKit

// eval's world "page": the agent's script run as the page's own code, so it
// sees the page's globals (a framework's state, a widget's callbacks,
// window.turnstile) and what it returns, a promise's value too, comes back
// as eval's does. The press guard that holds a Send, Pay or Delete in the
// agents' world can't hold one here: the page's own functions are in reach,
// and the page can change whatever the guard would wrap. So the person says
// yes first, once a task and origin, and the agent is told to send, pay and
// delete through click still. The yes is for the origin the card showed:
// a page that moved elsewhere before the script runs is asked anew, and the
// script itself checks the origin before any of it runs. It is never kept
// for a site (Always here): a press rule is kept by its first word, and
// Allow would be every Allow button's. Bypass, and the bench's own scripts,
// run it unasked, as their presses are.

enum AgentPageWorld {
    /// The yes's words: the card's question ("Allow Page Scripts?") and its
    /// button.
    static let label = "Allow Page Scripts"
    /// What the yes is kept under in Tab.approved; never a site's rule
    /// (AgentPermit.ruleLabel).
    static let ref = "eval-page"
    /// Task and origin pairs the person said yes for: the rest of the task's
    /// page scripts there run unasked.
    @MainActor static var allowed: Set<String> = []
    /// The origin each tab's open question is for, by task: a yes counts
    /// for that origin only.
    @MainActor static var asked: [UUID: (session: String, origin: String)] = [:]

    static func key(_ session: String, _ origin: String) -> String { session + " " + origin }

    /// A page's origin as location.origin says it: scheme, host and a port
    /// that isn't the scheme's own. Nil for an address that has none.
    static func origin(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        let shown = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        guard let port = url.port, port != (scheme == "https" ? 443 : 80) else { return "\(scheme)://\(shown)" }
        return "\(scheme)://\(shown):\(port)"
    }

    /// What the card says under the script.
    static func detail(_ origin: String) -> String {
        "The task's scripts would run on \(origin) as the page's own code, for the rest of this task: they can call the page's functions and send what the page can. Yab's checks before Send, Pay and Delete don't reach them."
    }
}

extension Bench {
    func evalInPage(_ tab: Tab, _ js: String, _ c: AgentCall) {
        let answer = c.answer, session = c.session
        guard let origin = AgentPageWorld.origin(tab.address) else {
            answer(["error": "world \"page\" runs on a website's page only; this tab shows none"])
            return
        }
        func run() {
            c.agents.touch(session, "eval in the page · \(tab.address?.host ?? "")")
            AgentPage.eval(tab.page, js, in: .page, origin: origin) { result in
                switch result {
                case .success(let got): answer(["value": Bench.capped(Bench.plain(got)), "world": "page"])
                // A script ending in undefined gave nothing back.
                case .failure(let error as NSError) where error.domain == WKErrorDomain && error.code == WKError.javaScriptResultTypeIsUnsupported.rawValue:
                    answer(["value": NSNull(), "world": "page"])
                case .failure(let error):
                    answer(["error": AgentPage.Said(error).localizedDescription])
                }
            }
        }
        guard let session, c.browser.prefs.asking(session) != .bypass else { run(); return }
        let key = AgentPageWorld.key(session, origin)
        if AgentPageWorld.allowed.contains(key) { run(); return }
        // The person's yes, for the origin it was asked on and no other.
        if let yes = tab.approved, yes.session == session, yes.ref == AgentPageWorld.ref {
            let asked = AgentPageWorld.asked.removeValue(forKey: tab.id)
            tab.approved = nil
            if Date().timeIntervalSince(yes.at) < 120, asked?.session == session, asked?.origin == origin {
                AgentPageWorld.allowed.insert(key)
                run()
                return
            }
        }
        if c.agents.session(session)?.parent != nil {
            answer(["error": "Page scripts need the user's yes, and a subagent can't ask the user; use eval without world, or report it to the parent"])
            return
        }
        if tab.declined.remove(session) != nil {
            AgentPageWorld.asked.removeValue(forKey: tab.id)
            answer(["error": "The person said not now to page scripts here. Use eval without world, in the agents' own world, instead."])
            return
        }
        AgentPageWorld.asked[tab.id] = (session, origin)
        c.agents.ask(tab, AgentPermit(kind: .press(label: AgentPageWorld.label, ref: AgentPageWorld.ref), session: session,
                                      detail: AgentPageWorld.detail(origin), draft: String(js.prefix(2000)), amount: "", pays: false))
        answer(["error": "Page scripts on \(origin) wait for the person's yes; asking them now", "asking": true])
    }
}

import Foundation
import WebKit

// eval's world "page": the agent's script run as the page's own code, so it
// sees the page's globals (a framework's state, a widget's callbacks,
// window.turnstile) and what it returns, a promise's value too, comes back
// as eval's does. The press guard that holds a Send, Pay or Delete in the
// agents' world can't hold one here: the page's own functions are in reach,
// and the page can change whatever the guard would wrap. So the person says
// yes first, once a task and site (or Always here, kept as a press's rule
// is), and the agent is told to send, pay and delete through click still.
// Bypass, and the bench's own scripts, run it unasked, as their presses are.

enum AgentPageWorld {
    /// The yes's words: the card's question ("Allow Page Scripts?") and its
    /// button, and the press rule Always here keeps for the site.
    static let label = "Allow Page Scripts"
    /// What the yes is kept under in Tab.approved.
    static let ref = "eval-page"
    /// Task and site pairs the person said yes for: the rest of the task's
    /// page scripts there run unasked.
    @MainActor static var allowed: Set<String> = []

    static func key(_ session: String, _ site: String) -> String { session + " " + site }

    /// What the card says under the script.
    static func detail(_ site: String) -> String {
        "The task's scripts would run on \(site) as the page's own code, for the rest of this task: they can call the page's functions and send what the page can. Yab's checks before Send, Pay and Delete don't reach them."
    }
}

extension Bench {
    func evalInPage(_ tab: Tab, _ js: String, _ c: AgentCall) {
        let answer = c.answer, session = c.session
        let site = AgentRules.site(tab.address)
        func run() {
            c.agents.touch(session, "eval in the page · \(tab.address?.host ?? "")")
            AgentPage.eval(tab.page, js, in: .page) { result in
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
        let key = AgentPageWorld.key(session, site)
        if AgentPageWorld.allowed.contains(key) { run(); return }
        if let yes = tab.approved, yes.session == session, yes.ref == AgentPageWorld.ref, Date().timeIntervalSince(yes.at) < 120 {
            tab.approved = nil
            AgentPageWorld.allowed.insert(key)
            run()
            return
        }
        Bench.decide(AgentPageWorld.label, ["detail": AgentPageWorld.detail(site), "draft": String(js.prefix(2000))],
                     ref: AgentPageWorld.ref, in: tab, session: session,
                     go: { AgentPageWorld.allowed.insert(key); run() },
                     refuse: { answer(["error": $0 + ". Use eval without world, in the agents' own world, instead."]) },
                     asking: { answer(["error": $0, "asking": true]) })
    }
}

import Foundation

// The agents' requests tool: what a tab's document loaded, how long each load
// took and what it came back with, what the ad and tracker lists or the local
// network guard stopped and by which rule, and the fetches and XHRs that
// failed. Read only; nothing here changes the page or what it loads, except
// `watch`, which starts the page log (DevRelay) that Developer Tools' card
// starts, for fetches and XHRs from then on.

extension Bench {
    func handleAgentRequests(_ c: AgentCall) {
        let request = c.request, answer = c.answer
        guard let tab = find(request, in: c.browser), !tab.gone else { answer(missing(request)); return }
        guard !tab.shy else { answer(["error": "Private tabs are not read"]); return }
        if let session = c.session, session != Agents.script, let known = c.agents.session(session), !known.state.live {
            answer(["error": "this task has ended or was stopped by the user: stop now"])
            return
        }
        guard let page = tab.address, ["http", "https"].contains(page.scheme?.lowercased() ?? "") else {
            answer(["error": "requests reads a website's tab; this one shows no website"])
            return
        }
        c.agents.touch(c.session, "requests · \(page.host() ?? "")")
        let limit = min(200, max(1, request["limit"] as? Int ?? 100))
        let filter = (request["filter"] as? String ?? "").lowercased()
        let only = request["only"] as? String ?? "all"
        let slow = max(0, request["slowMs"] as? Int ?? 1000)
        if request["watch"] as? Bool == true, !tab.devListening { tab.listenDev(true) }
        let host = page.host()?.lowercased() ?? ""
        let site = PageScripts.host(of: page) ?? host
        let chromium = tab.builtPage as? ChromiumPage
        var out: [String: Any] = ["tab": tab.id.uuidString, "url": AgentRequests.safe(page.absoluteString),
                                  "engine": chromium == nil ? "webKit" : "chromium",
                                  "documentAt": tab.documentAt.ISO8601Format()]
        let shield = Shield.shared
        out["blocking"] = ["on": c.browser.prefs.shielded && !shield.isOff(on: site), "site": site,
                           "change": "native_apply site.set_shield (turning it off asks the person); native_context with site reads it"]
        func matches(_ url: String) -> Bool { filter.isEmpty || url.lowercased().contains(filter) }

        Task { @MainActor in
            // What the page itself kept: Resource Timing, read from the
            // agents' world. A page that never arrived has none.
            var timing: [String: Any]?
            if tab.failure == nil || tab.loading {
                timing = await withCheckedContinuation { done in
                    AgentPage.run(tab, AgentRequests.timing, ["limit": 1000]) { result in
                        if case .success(let value) = result { done.resume(returning: value as? [String: Any]) }
                        else { done.resume(returning: nil) }
                    }
                }
            }
            let origin = timing?["origin"] as? Double
            func since(_ ms: Double?) -> Int? { guard let ms, let origin else { return nil }; return Int((ms - origin).rounded()) }

            var document: [String: Any] = [:]
            if let failure = tab.failure, !tab.loading { document["failure"] = failure }
            if let nav = timing?["navigation"] as? [String: Any] {
                for key in ["status", "ms", "protocol", "bytes"] { document[key] = nav[key] }
            }
            if let ready = timing?["ready"] { document["readyState"] = ready }
            out["document"] = document

            // Stopped loads, with the rule where it can be named.
            var blocked: [[String: Any]] = []
            var blockedCount = 0
            var named = false
            if let chromium {
                let status = await chromium.shieldStatus()
                blockedCount = status["blocked"] as? Int ?? 0
                for stop in status["recent"] as? [[String: Any]] ?? [] {
                    guard let url = stop["url"] as? String, matches(url) else { continue }
                    var row: [String: Any] = ["url": AgentRequests.safe(url), "by": "shield",
                                              "kind": AgentRequests.kind(stop["kind"] as? Int ?? 0)]
                    if let rule = stop["rule"] as? String, !rule.isEmpty { row["rule"] = rule }
                    if let at = since(stop["at"] as? Double) { row["at"] = at }
                    if stop["top"] as? Bool == true { row["document"] = true }
                    blocked.append(row)
                }
                named = true
            } else {
                let loads = tab.blockedLoads.loads
                blockedCount = loads.count + tab.blockedLoads.dropped
                let shown = loads.filter { matches($0.url) }
                let rules = await ShieldChromium.explain(shown.filter { $0.by == "shield" }.map { (url: $0.url, page: host) })
                named = rules != nil
                var next = (rules ?? []).makeIterator()
                for load in shown {
                    var row: [String: Any] = ["url": AgentRequests.safe(load.url), "by": load.by]
                    if let at = since(load.at.timeIntervalSince1970 * 1000) { row["at"] = at }
                    if load.by == "shield", let rule = next.next() {
                        if let words = rule["rule"] as? String, !words.isEmpty { row["rule"] = words }
                        if let kind = rule["kind"] as? String { row["kind"] = kind + " (likely)" }
                    }
                    blocked.append(row)
                }
            }
            out["blocked"] = Array(blocked.suffix(limit))
            out["blockedCount"] = blockedCount

            // Each load the page made, as Resource Timing has it.
            var requests: [[String: Any]] = []
            for row in timing?["resources"] as? [[String: Any]] ?? [] {
                guard let url = row["url"] as? String, matches(url) else { continue }
                let status = row["status"] as? Int ?? 0, ms = row["ms"] as? Int ?? 0
                switch only {
                case "failed": guard status >= 400 else { continue }
                case "slow": guard ms >= slow else { continue }
                case "blocked": continue
                default: break
                }
                var clean = row
                clean["url"] = AgentRequests.safe(url)
                requests.append(clean)
            }
            out["requests"] = Array(requests.suffix(limit))
            out["requestsTotal"] = timing?["total"] as? Int ?? 0
            if (timing?["total"] as? Int ?? 0) >= (timing?["buffer"] as? Int ?? .max) { out["requestsBufferFull"] = true }

            // Fetches and XHRs the page log heard, with their status or
            // failure: from when it started listening.
            out["watching"] = tab.devListening || tab.isLocal
            if tab.devListening || tab.isLocal {
                let heard = tab.devLog.requests.filter { matches($0.url) && (only != "failed" || $0.failed) && (only != "slow" || $0.ms >= slow) && only != "blocked" }
                out["fetches"] = heard.suffix(limit).map { row -> [String: Any] in
                    var line: [String: Any] = ["url": AgentRequests.safe(row.url), "method": row.method, "status": row.status, "ms": row.ms, "type": row.kind]
                    if let failure = row.failure { line["failure"] = failure }
                    if let sent = since(row.sent) { line["at"] = sent }
                    return line
                }
            }

            // What the page said in its console meanwhile: errors and
            // warnings, a row for each kind, counted.
            if tab.devListening || tab.isLocal {
                out["console"] = tab.devLog.entries.filter { matches($0.text) || matches($0.source) }.suffix(min(limit, 50)).map { row -> [String: Any] in
                    ["level": row.level.rawValue, "text": AgentRequests.words(String(row.text.prefix(1000))), "url": AgentRequests.safe(row.source), "count": row.count]
                }
            }

            var notes: [String] = []
            if !named, blocked.contains(where: { $0["by"] as? String == "shield" }) {
                notes.append("WebKit says only that its ad and tracker lists stopped a load, not which rule: rules are named while Yab's Chromium helper is running.")
            }
            notes.append("at and start are ms after the document began. status 0 means not told: a cross-origin load without Timing-Allow-Origin, one served from a cache, or a failed one.")
            notes.append("Loads the lists stopped never reach the page, so they are in blocked, not requests.")
            if !(tab.devListening || tab.isLocal) { notes.append("watch: true starts a log of fetches and XHRs with their status and failures, and of console errors and warnings, from then on; reload to see the page's first ones.") }
            if timing == nil, tab.failure == nil { notes.append("The page's own timing could not be read.") }
            out["notes"] = notes
            answer(out)
        }
    }
}

enum AgentRequests {
    /// Resource Timing for the document, run as a function body in the
    /// agents' world; `limit` caps what comes back.
    static let timing = """
        const p = performance, nav = p.getEntriesByType('navigation')[0], all = p.getEntriesByType('resource');
        const row = e => ({url: e.name, type: e.initiatorType || 'navigation', start: Math.round(e.startTime),
          ms: Math.round(e.duration), status: e.responseStatus || 0, bytes: e.transferSize || 0,
          protocol: e.nextHopProtocol || '', cached: e.transferSize === 0 && e.decodedBodySize > 0});
        return {origin: p.timeOrigin, ready: document.readyState, total: all.length, buffer: 250,
                navigation: nav ? row(nav) : null, resources: all.slice(-limit).map(row)};
        """

    /// Shield's kinds of load (shield_engine.h), by name.
    static func kind(_ bits: Int) -> String {
        let names: [(Int, String)] = [(1, "script"), (2, "image"), (4, "style"), (8, "font"), (16, "media"), (32, "fetch"),
                                      (64, "socket"), (128, "ping"), (256, "other"), (512, "document"), (1024, "popup")]
        return names.filter { bits & $0.0 != 0 }.map(\.1).joined(separator: ",")
    }

    /// A console line with bearer tokens and secret-named values redacted,
    /// as devtools_console has it.
    static func words(_ text: String) -> String {
        DevCopy.clean(text).replacingOccurrences(of: "(?i)(bearer\\s+)[A-Za-z0-9._~+/-]+", with: "$1[redacted]", options: .regularExpression)
            .replacingOccurrences(of: "(?i)((?:access_token|refresh_token|api_key|authorization|password|secret|session_token)[=:]\\s*)[^\\s&,;]+", with: "$1[redacted]", options: .regularExpression)
    }

    /// An address with nothing secret in it: no user or password, no
    /// fragment, and query values whose names sound like secrets redacted.
    nonisolated static func safe(_ text: String) -> String {
        guard var u = URLComponents(string: text) else { return "" }
        u.user = nil; u.password = nil; u.fragment = nil
        let hidden = ["token", "key", "auth", "secret", "password", "session", "signature", "code"]
        u.queryItems = u.queryItems?.map { item in hidden.contains(where: { item.name.lowercased().contains($0) }) ? URLQueryItem(name: item.name, value: "[redacted]") : item }
        return u.string ?? ""
    }
}

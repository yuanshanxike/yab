import Foundation
import Testing
@testable import Fast

// The requests tool's words: addresses with nothing secret left in them,
// Shield's kinds by name, console lines with tokens redacted.
@Suite struct AgentRequestsTests {
    @Test func addressesLoseTheirSecrets() {
        let safe = AgentRequests.safe("https://ada:pw@api.example.com/v1/items?id=7&access_token=abc&sessionId=s1#frag")
        #expect(safe.hasPrefix("https://api.example.com/v1/items?id=7&access_token="))
        #expect(!safe.contains("abc") && !safe.contains("s1") && !safe.contains("ada") && !safe.contains("pw@") && !safe.contains("frag"))
        #expect(safe.contains("redacted"))
        #expect(AgentRequests.safe("https://cdn.example.com/app.js") == "https://cdn.example.com/app.js")
    }

    @Test func kindsByName() {
        #expect(AgentRequests.kind(1) == "script")
        #expect(AgentRequests.kind(2 | 32) == "image,fetch")
        #expect(AgentRequests.kind(0) == "")
    }

    @Test func consoleLinesLoseTheirTokens() {
        #expect(AgentRequests.words("401 with Bearer abc.def") == "401 with Bearer [redacted]")
        #expect(AgentRequests.words("bad api_key=XYZ123 for host") == "bad api_key=[redacted] for host")
    }

    @Test func pageScriptsAreAskedOnceATaskAndOrigin() {
        #expect(AgentPageWorld.key("task1", "https://github.com") != AgentPageWorld.key("task1", "https://gitlab.com"))
        #expect(AgentPageWorld.detail("https://github.com").contains("https://github.com"))
    }

    // As location.origin says it, which the script checks before it runs.
    @Test func originsAsThePageSaysThem() {
        #expect(AgentPageWorld.origin(URL(string: "https://GitHub.com/a/b?c=1")) == "https://github.com")
        #expect(AgentPageWorld.origin(URL(string: "https://github.com:443/x")) == "https://github.com")
        #expect(AgentPageWorld.origin(URL(string: "http://localhost:8080/")) == "http://localhost:8080")
        #expect(AgentPageWorld.origin(URL(string: "https://sub.example.com/")) != AgentPageWorld.origin(URL(string: "https://example.com/")))
        #expect(AgentPageWorld.origin(URL(string: "about:blank")) == nil)
        #expect(AgentPageWorld.origin(nil) == nil)
    }

    // Kept for no site: Allow would be every Allow button's rule.
    @Test func pageScriptsAreNeverASitesRule() {
        let permit = AgentPermit(kind: .press(label: AgentPageWorld.label, ref: AgentPageWorld.ref), session: "t", detail: "")
        #expect(permit.ruleLabel == nil)
        let send = AgentPermit(kind: .press(label: "Send", ref: "e12"), session: "t", detail: "")
        #expect(send.ruleLabel == "Send")
    }
}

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

    @Test func pageScriptsAreAskedOnceATaskAndSite() {
        #expect(AgentPageWorld.key("task1", "github.com") != AgentPageWorld.key("task1", "gitlab.com"))
        #expect(AgentPageWorld.detail("github.com").contains("github.com"))
    }
}

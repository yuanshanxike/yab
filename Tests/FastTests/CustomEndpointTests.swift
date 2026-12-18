import Foundation
import Testing
@testable import Fast

/// A model endpoint of your own (CustomEndpoint): the address tidied the
/// way each agent wants it, the key sent nowhere plain http could leak it,
/// and the runs reaching it by env and `-c` overrides alone.
@MainActor
struct CustomEndpointTests {
    private let magpie = CustomEndpoint(name: "magpie", url: "https://magpie.example.com/v1", model: "magpie-large")

    @Test func claudeTakesTheAddressWithoutV1() {
        #expect(CustomEndpoint.tidy(" https://gw.example.com/v1/ ", .anthropic) == "https://gw.example.com")
        #expect(CustomEndpoint.tidy("https://gw.example.com/v1/messages", .anthropic) == "https://gw.example.com")
        #expect(CustomEndpoint.tidy("https://gw.example.com/anthropic", .anthropic) == "https://gw.example.com/anthropic")
    }

    @Test func codexTakesTheAddressAsGivenWithoutResponses() {
        #expect(CustomEndpoint.tidy("https://gw.example.com/v1/", .openai) == "https://gw.example.com/v1")
        #expect(CustomEndpoint.tidy("https://gw.example.com/v1/responses", .openai) == "https://gw.example.com/v1")
    }

    @Test func plainHttpOnlyNearby() {
        #expect(CustomEndpoint.tidy("http://localhost:4000/v1", .openai) == "http://localhost:4000/v1")
        #expect(CustomEndpoint.tidy("http://127.0.0.1:8080", .anthropic) == "http://127.0.0.1:8080")
        #expect(CustomEndpoint.tidy("http://192.168.1.20:4000/v1", .openai) != nil)
        #expect(CustomEndpoint.tidy("http://magpie.tail1234.ts.net/v1", .openai) != nil)
        #expect(CustomEndpoint.tidy("http://gw.example.com/v1", .openai) == nil)
        #expect(CustomEndpoint.tidy("http://172.32.0.1/v1", .openai) == nil)
        #expect(CustomEndpoint.tidy("ftp://gw.example.com", .openai) == nil)
        #expect(CustomEndpoint.tidy("gw.example.com/v1", .openai) == nil)
        #expect(CustomEndpoint.tidy("https://user:pw@gw.example.com", .openai) == nil)
    }

    @Test func claudeRunsGetTheAddressKeyAndModel() {
        let endpoint = CustomEndpoint(name: "magpie", url: "https://magpie.example.com", model: "magpie-large")
        let env = endpoint.apply(to: ["PATH": "/usr/bin"], format: .anthropic, key: "sk-test")
        #expect(env["ANTHROPIC_BASE_URL"] == "https://magpie.example.com")
        #expect(env["ANTHROPIC_API_KEY"] == "sk-test")
        #expect(env["ANTHROPIC_AUTH_TOKEN"] == "sk-test")
        for name in CustomEndpoint.modelNames { #expect(env[name] == "magpie-large") }
        #expect(env[CustomEndpoint.codexKey] == nil)
        #expect(env["PATH"] == "/usr/bin")
    }

    @Test func codexRunsGetOnlyTheirKey() {
        let env = magpie.apply(to: ["ANTHROPIC_BASE_URL": "https://old.example.com"], format: .openai, key: "sk-test")
        #expect(env[CustomEndpoint.codexKey] == "sk-test")
        #expect(env["ANTHROPIC_BASE_URL"] == nil)
    }

    @Test func codexOverridesMakeAProviderOfItsOwn() {
        let args = magpie.codexOverrides()
        let values = args.indices.filter { args[$0] == "-c" }.map { args[$0 + 1] }
        #expect(values.contains("model_provider=\"yab_endpoint\""))
        #expect(values.contains("model_providers.yab_endpoint.base_url=\"https://magpie.example.com/v1\""))
        #expect(values.contains("model_providers.yab_endpoint.env_key=\"YAB_ENDPOINT_API_KEY\""))
        #expect(values.contains("model_providers.yab_endpoint.wire_api=\"responses\""))
    }

    @Test func tomlStringsAreEscaped() {
        #expect(CustomEndpoint.toml("a\"b\\c\nd") == "\"a\\\"b\\\\cd\"")
    }

    @Test func aCodexTaskOnAnEndpointRunsItsModelAfterThePersonsProvider() {
        let launch = Agents.Launch(me: "/Yab", mcp: ["mcp"], brief: "BRIEF", thread: nil, fork: nil, full: false,
                                   model: "magpie-large", effort: nil, endpoint: magpie)
        let args = Agents.codexArgs(launch, serving: false, browserOnly: ["-c", "model_provider=\"mine\""], message: "hi")
        let mine = args.firstIndex(of: "model_provider=\"mine\"")
        let ours = args.firstIndex(of: "model_provider=\"yab_endpoint\"")
        #expect(mine != nil && ours != nil && mine! < ours!)
        #expect(args.firstIndex(of: "-m").map { args[$0 + 1] } == "magpie-large")
        #expect(!args.contains { $0.hasPrefix("model_reasoning_effort") })
    }

    @Test func yabsOwnCodexHelpersReachTheEndpointToo() {
        let args = PlanText.codexArgs("x", out: "/tmp/o", model: "gpt-5.5-mini", effort: "low", endpoint: magpie)
        #expect(args.firstIndex(of: "-m").map { args[$0 + 1] } == "magpie-large")
        #expect(args.contains("model_provider=\"yab_endpoint\""))
        #expect(!args.contains("model_reasoning_effort=\"low\""))
        #expect(args.last == "x")
    }

    @Test func accountsSavedBeforeEndpointsStillRead() throws {
        let old = #"{"id":"claude.key.abc123","cli":"claude","tail":"…1234"}"#
        let account = try JSONDecoder().decode(PlanAccount.self, from: Data(old.utf8))
        #expect(account.endpoint == nil)
        #expect(account.keyed)
        let mine = PlanAccount(id: "codex.endpoint.abc123", cli: "codex", tail: "…1234", endpoint: magpie)
        let back = try JSONDecoder().decode(PlanAccount.self, from: JSONEncoder().encode(mine))
        #expect(back == mine)
        #expect(back.title == "magpie")
    }

    @Test func anEndpointAccountsEnvCarriesItsEndpoint() {
        let account = PlanAccount(id: "claude.endpoint.abc123", cli: "claude", tail: "…1234",
                                  endpoint: CustomEndpoint(name: "magpie", url: "https://magpie.example.com", model: "m"))
        let env = PlanAccounts.environment(account, base: ["CLAUDE_CODE_OAUTH_TOKEN": "t"], secret: { _ in "sk-test" })
        #expect(env["ANTHROPIC_BASE_URL"] == "https://magpie.example.com")
        #expect(env["ANTHROPIC_API_KEY"] == "sk-test")
        #expect(env["CLAUDE_CODE_OAUTH_TOKEN"] == nil)
    }

    // MARK: - Detect API

    @Test func detectAsksResponsesFirstForOtherModels() {
        let urls = CustomEndpoint.probes("https://gw.example.com/", model: "magpie-large").map(\.url)
        #expect(urls == [
            "https://gw.example.com/responses",
            "https://gw.example.com/v1/responses",
            "https://gw.example.com/v1/messages",
            "https://gw.example.com/chat/completions",
            "https://gw.example.com/v1/chat/completions",
        ])
    }

    @Test func detectAsksMessagesFirstForClaudeAndTakesAPastedRoute() {
        let probes = CustomEndpoint.probes("https://gw.example.com/v1/chat/completions", model: "claude-sonnet-4-6")
        #expect(probes.first == CustomEndpoint.Probe(route: .messages, base: "https://gw.example.com", url: "https://gw.example.com/v1/messages"))
        #expect(probes.map(\.url) == [
            "https://gw.example.com/v1/messages",
            "https://gw.example.com/v1/responses",
            "https://gw.example.com/v1/chat/completions",
        ])
    }

    @Test func detectCountsOnlyARouteItsOwnReply() {
        let probes = CustomEndpoint.probes("http://localhost:4000", model: "magpie-large")
        let responses = probes[0], responsesV1 = probes[1], messages = probes[2], chat = probes[3]
        typealias A = CustomEndpoint.Answer
        let missing = A(code: 404), replied = A(code: 200, fits: true)
        #expect(CustomEndpoint.verdict([(responses, missing), (responsesV1, replied)]) == .speaks(.openai, "http://localhost:4000/v1"))
        #expect(CustomEndpoint.verdict([(responses, missing), (responsesV1, missing), (messages, replied)])
                == .speaks(.anthropic, "http://localhost:4000"))
        #expect(CustomEndpoint.verdict([(responses, missing), (responsesV1, missing), (messages, missing), (chat, replied)]) == .chatOnly)
        // A proxy that says 200 to anything, in a body no API sends.
        #expect(CustomEndpoint.verdict([(responses, A(code: 200)), (messages, A(code: 200))]) == .unknown)
        // 400 or 422 everywhere is no proof of any API: pick it by hand.
        let disliked = A(code: 400)
        #expect(CustomEndpoint.verdict([(responses, disliked), (responsesV1, disliked), (messages, A(code: 422)), (chat, disliked)]) == .unknown)
        // A key turned down on one route doesn't hide another that replied.
        #expect(CustomEndpoint.verdict([(responses, A(code: 401)), (responsesV1, missing), (messages, replied)])
                == .speaks(.anthropic, "http://localhost:4000"))
        #expect(CustomEndpoint.verdict([(responses, A(code: 401)), (responsesV1, A(code: 403)), (messages, missing)]) == .refused)
        #expect(CustomEndpoint.verdict([(responses, A(code: nil))]) == .unreachable)
    }

    @Test func aReplyFitsOnlyItsOwnAPI() {
        func data(_ text: String) -> Data { Data(text.utf8) }
        let message = data(#"{"id":"msg_1","type":"message","role":"assistant","content":[]}"#)
        let response = data(#"{"id":"resp_1","object":"response","output":[]}"#)
        let completion = data(#"{"id":"c_1","object":"chat.completion","choices":[]}"#)
        let error = data(#"{"error":{"message":"not found","type":"invalid_request_error"}}"#)
        #expect(CustomEndpoint.fits(.messages, message) && !CustomEndpoint.fits(.messages, response))
        #expect(CustomEndpoint.fits(.responses, response) && !CustomEndpoint.fits(.responses, completion))
        #expect(CustomEndpoint.fits(.chat, completion) && !CustomEndpoint.fits(.chat, message))
        #expect(!CustomEndpoint.fits(.messages, error) && !CustomEndpoint.fits(.responses, error) && !CustomEndpoint.fits(.chat, error))
        #expect(!CustomEndpoint.fits(.responses, data("<html>ok</html>")))
    }

    @Test func aKeptKeyStaysWithItsServer() {
        #expect(CustomEndpoint.sameServer("https://gw.example.com/v1", "https://GW.example.com:443/v2"))
        #expect(CustomEndpoint.sameServer("http://localhost:4000", "http://localhost:4000/v1"))
        #expect(!CustomEndpoint.sameServer("https://gw.example.com", "https://other.example.com"))
        #expect(!CustomEndpoint.sameServer("https://gw.example.com", "http://gw.example.com"))
        #expect(!CustomEndpoint.sameServer("http://localhost:4000", "http://localhost:4001"))
        #expect(!CustomEndpoint.sameServer("https://gw.example.com", "not an address"))
    }
}

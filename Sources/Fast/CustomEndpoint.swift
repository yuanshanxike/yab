import Foundation
import YabStore

// A model endpoint of your own: a gateway or a server you run (LiteLLM, a
// company proxy, a local model) that speaks one of the two APIs the agents
// Yab runs already speak. Added from Models › Add Account as Custom
// Endpoint, it is an API key account like the others (PlanAccounts, `tail`
// set), with where to send it and which model to ask for:
//
// - Anthropic Messages: Claude Code runs it, ANTHROPIC_BASE_URL set to the
//   endpoint and the key as both ANTHROPIC_API_KEY (x-api-key) and
//   ANTHROPIC_AUTH_TOKEN (Bearer), so either kind of gateway takes it. Every
//   model alias Claude Code knows (opus, sonnet, haiku, the subagents')
//   names the endpoint's model, so Yab's own helpers that ask for "haiku"
//   reach it too.
// - OpenAI Responses: Codex runs it, a provider of its own given by `-c`
//   overrides (never written to the config.toml its folder shares with
//   ~/.codex), its key read from an environment variable only this
//   account's runs get. Codex speaks only the Responses API now: an
//   endpoint with Chat Completions alone can't be run by it.
//
// The key stays in this Mac's keychain under the account's id, as every
// key account's does (AgentKey.secret). A task on the account always asks
// for the endpoint's model, whatever the chat's picker says: the plans'
// model names mean nothing to it.
struct CustomEndpoint: Codable, Equatable, Sendable {
    /// What you call it: "magpie".
    var name: String
    /// Where it is, as you gave it, tidied (CustomEndpoint.tidy).
    var url: String
    /// The model it is asked for, by the endpoint's own name for it.
    var model: String

    /// Which API it speaks, and so which agent runs it.
    enum Format: String, CaseIterable, Identifiable, Sendable {
        case anthropic, openai
        var id: String { rawValue }

        var cli: String { self == .openai ? "codex" : "claude" }
        var title: String { self == .openai ? "OpenAI Responses" : "Anthropic Messages" }
        /// What the field shows before anything is typed.
        var placeholder: String { self == .openai ? "https://gateway.example.com/v1" : "https://gateway.example.com" }

        static func of(_ cli: String) -> Format { cli == "codex" ? .openai : .anthropic }
    }

    /// The env name Codex reads this account's key from.
    static let codexKey = "YAB_ENDPOINT_API_KEY"
    /// Codex's name for the provider the overrides make.
    static let codexProvider = "yab_endpoint"

    /// Claude Code's names for the endpoint, its key and its models.
    static let baseURL = "ANTHROPIC_BASE_URL"
    static let authToken = "ANTHROPIC_AUTH_TOKEN"
    static let modelNames = [
        "ANTHROPIC_MODEL", "ANTHROPIC_DEFAULT_OPUS_MODEL", "ANTHROPIC_DEFAULT_SONNET_MODEL",
        "ANTHROPIC_DEFAULT_HAIKU_MODEL", "ANTHROPIC_SMALL_FAST_MODEL", "CLAUDE_CODE_SUBAGENT_MODEL",
    ]
    /// Every name an endpoint account sets, taken off again when a task
    /// moves on to another account.
    static let envNames = [baseURL, authToken, codexKey] + modelNames

    // MARK: - the address

    /// The address as the agent wants it: no spaces, no slash at the end,
    /// and for Claude Code no /v1 either (it adds /v1/messages itself).
    /// Nil when it is no address Yab sends a key to: https, or http to this
    /// Mac or a private network only.
    static func tidy(_ given: String, _ format: Format) -> String? {
        var url = given.trimmingCharacters(in: .whitespacesAndNewlines)
        while url.hasSuffix("/") { url.removeLast() }
        if format == .anthropic {
            for tail in ["/v1/messages", "/v1"] where url.lowercased().hasSuffix(tail) {
                url.removeLast(tail.count)
                break
            }
            while url.hasSuffix("/") { url.removeLast() }
        } else if url.lowercased().hasSuffix("/responses") {
            url.removeLast("/responses".count)
        }
        guard let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil
        else { return nil }
        if scheme == "https" { return url }
        return scheme == "http" && nearby(host) ? url : nil
    }

    /// This Mac, the local network, or a tailnet: where plain http keeps the
    /// key off the internet.
    static func nearby(_ host: String) -> Bool {
        let host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if ["localhost", "::1"].contains(host) || host.hasSuffix(".localhost") || host.hasSuffix(".local")
            || host.hasSuffix(".ts.net") || host.hasSuffix(".internal") || host.hasSuffix(".lan") { return true }
        let bytes = host.split(separator: ".").compactMap { UInt8($0) }
        guard bytes.count == 4, host.split(separator: ".").count == 4 else { return false }
        switch (bytes[0], bytes[1]) {
        case (127, _), (10, _), (192, 168): return true
        case (172, 16...31): return true
        case (100, 64...127): return true // tailnets (CGNAT)
        default: return false
        }
    }

    /// Whether two addresses are the same server: scheme, host and port.
    /// A key kept for one is never sent to another.
    static func sameServer(_ one: String, _ other: String) -> Bool {
        func server(_ url: String) -> (String, String, Int)? {
            guard let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(),
                  let host = parts.host?.lowercased() else { return nil }
            return (scheme, host, parts.port ?? (scheme == "http" ? 80 : 443))
        }
        guard let one = server(one), let other = server(other) else { return false }
        return one == other
    }

    /// Its host, for the row: "gateway.example.com".
    var host: String { URLComponents(string: url)?.host ?? url }

    // MARK: - how a run reaches it

    /// The env a run on this endpoint gets, `key` being the account's key
    /// (nil while only looking, which never loads one).
    func apply(to env: [String: String], format: Format, key: String?) -> [String: String] {
        var env = env
        for name in Self.envNames { env[name] = nil }
        switch format {
        case .anthropic:
            env[Self.baseURL] = url
            env[AgentKey.anthropic] = key
            env[Self.authToken] = key
            for name in Self.modelNames { env[name] = model }
        case .openai:
            env[Self.codexKey] = key
        }
        return env
    }

    /// Codex's overrides for a run on this endpoint: a provider of its own,
    /// chosen, with the model asked for.
    func codexOverrides() -> [String] {
        let provider = "model_providers.\(Self.codexProvider)"
        return [
            "-c", "model_provider=\(Self.toml(Self.codexProvider))",
            "-c", "\(provider).name=\(Self.toml(name))",
            "-c", "\(provider).base_url=\(Self.toml(url))",
            "-c", "\(provider).env_key=\(Self.toml(Self.codexKey))",
            "-c", "\(provider).wire_api=\"responses\"",
        ]
    }

    /// A TOML basic string: quotes and backslashes escaped, no control
    /// characters.
    static func toml(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            default: if scalar.value >= 0x20 && scalar.value != 0x7F { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }

    // MARK: - checking it once

    /// Its own session, no cookies, no cache, and no redirects followed:
    /// the key goes to the endpoint and nowhere a reply points to.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration, delegate: Stay(), delegateQueue: nil)
    }()

    private final class Stay: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    /// The endpoint's list of models, asked with the key. 401 or 403 is a
    /// key it doesn't know; a gateway with no list (404, 405) is taken on
    /// trust, since the task itself will say. A test world answers from
    /// YAB_AGENT_KEY_CHECK, as AgentKey.check does.
    static func check(_ endpoint: CustomEndpoint, _ format: Format, key: String) async -> AgentKey.Check {
        if Store.testing, let given = ProcessInfo.processInfo.environment["YAB_AGENT_KEY_CHECK"] {
            return given == "refused" ? .refused : given == "unreachable" ? .unreachable : .taken
        }
        if Store.testing { return .unreachable }
        let path = format == .anthropic ? "/v1/models" : "/models"
        guard let url = URL(string: endpoint.url + path) else { return .unreachable }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        if format == .anthropic {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        guard let (_, response) = try? await session.data(for: request), let code = (response as? HTTPURLResponse)?.statusCode
        else { return .unreachable }
        if code == 401 || code == 403 { return .refused }
        return code < 500 ? .taken : .unreachable
    }

    // MARK: - finding out which API it speaks

    /// The routes Detect API asks at, in the order it asks.
    enum Route: Equatable, Sendable { case messages, responses, chat }

    struct Probe: Equatable, Sendable {
        var route: Route
        /// The address the account would keep, were this the one.
        var base: String
        /// Where the probe goes.
        var url: String
    }

    /// What Detect API found.
    enum Detected: Equatable, Sendable {
        /// It answered on a route an agent runs: the API, and the address
        /// to keep for it.
        case speaks(Format, String)
        /// Only Chat Completions answered, which neither agent runs.
        case chatOnly
        case refused
        case unreachable
        /// It answered, but on none of the routes.
        case unknown
    }

    /// Every route worth asking at for an address typed however a person
    /// has it: with or without /v1, or the whole route pasted. A Claude
    /// model asks the Messages API first, anything else the Responses API.
    static func probes(_ given: String, model: String) -> [Probe] {
        var url = given.trimmingCharacters(in: .whitespacesAndNewlines)
        while url.hasSuffix("/") { url.removeLast() }
        for tail in ["/v1/messages", "/messages", "/responses", "/chat/completions"] where url.lowercased().hasSuffix(tail) {
            url.removeLast(tail.count)
            break
        }
        while url.hasSuffix("/") { url.removeLast() }
        var root = url
        if root.lowercased().hasSuffix("/v1") { root.removeLast(3) }
        let bases = url.lowercased().hasSuffix("/v1") ? [url] : [url, url + "/v1"]
        let messages = [Probe(route: .messages, base: root, url: root + "/v1/messages")]
        let responses = bases.map { Probe(route: .responses, base: $0, url: $0 + "/responses") }
        let chat = bases.map { Probe(route: .chat, base: $0, url: $0 + "/chat/completions") }
        let claude = model.lowercased().contains("claude")
        return (claude ? messages + responses : responses + messages) + chat
    }

    /// One probe's answer: its status (nil: no answer at all) and whether
    /// the body is the route's own reply, not just any JSON a proxy sends.
    struct Answer: Equatable, Sendable {
        var code: Int?
        var fits = false
    }

    /// What the answers add up to. Only a 2xx whose body is that API's own
    /// reply counts: a 400 or 422 is what any gateway says to a route it
    /// doesn't have as readily as to a question it disliked, so those leave
    /// it unknown, the API to pick by hand. With no reply anywhere, a key
    /// turned down on any route is a key it doesn't know.
    static func verdict(_ answers: [(Probe, Answer)]) -> Detected {
        let replied = answers.filter { ($0.1.code ?? 0) >= 200 && ($0.1.code ?? 0) < 300 && $0.1.fits }
        if let hit = replied.first(where: { $0.0.route != .chat }) {
            return hit.0.route == .messages ? .speaks(.anthropic, hit.0.base) : .speaks(.openai, hit.0.base)
        }
        if !replied.isEmpty { return .chatOnly }
        if answers.allSatisfy({ $0.1.code == nil }) { return .unreachable }
        if answers.contains(where: { $0.1.code == 401 || $0.1.code == 403 }) { return .refused }
        return .unknown
    }

    /// Whether a reply's body is what the route itself sends back.
    static func fits(_ route: Route, _ data: Data) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        switch route {
        case .messages:
            return json["type"] as? String == "message" && json["content"] is [Any]
        case .responses:
            return json["object"] as? String == "response" || (json["output"] is [Any] && json["choices"] == nil)
        case .chat:
            return json["choices"] is [Any]
        }
    }

    /// Asks the endpoint, with the key, the smallest question each route
    /// takes, until an agent's route answers: a few tokens on its bill. A
    /// test world answers from YAB_ENDPOINT_DETECT ("anthropic", "openai",
    /// "chat", "refused", "unreachable").
    static func detect(_ given: String, model: String, key: String) async -> Detected {
        if Store.testing {
            switch ProcessInfo.processInfo.environment["YAB_ENDPOINT_DETECT"] {
            case "anthropic": return .speaks(.anthropic, given)
            case "openai": return .speaks(.openai, given)
            case "chat": return .chatOnly
            case "refused": return .refused
            default: return .unreachable
            }
        }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        var answers: [(Probe, Answer)] = []
        for probe in probes(given, model: model) {
            let answer = await ask(probe, model: model, key: key)
            // Nothing there at all: every other route is on the same host.
            if answer.code == nil, answers.isEmpty { return .unreachable }
            answers.append((probe, answer))
            if probe.route != .chat, answer.fits, let code = answer.code, (200..<300).contains(code) { break }
        }
        return verdict(answers)
    }

    private static func ask(_ probe: Probe, model: String, key: String) async -> Answer {
        guard let url = URL(string: probe.url) else { return Answer(code: nil) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let body: [String: Any]
        switch probe.route {
        case .messages:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = ["model": model, "max_tokens": 1, "messages": [["role": "user", "content": "Hi"]]]
        case .responses:
            body = ["model": model, "input": "Hi", "max_output_tokens": 16]
        case .chat:
            body = ["model": model, "max_tokens": 1, "messages": [["role": "user", "content": "Hi"]]]
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await session.data(for: request), let code = (response as? HTTPURLResponse)?.statusCode
        else { return Answer(code: nil) }
        return Answer(code: code, fits: fits(probe.route, data))
    }

    // MARK: - words

    static func refused(_ name: String) -> String { "\(name) didn’t take this key. Check it and paste it again." }
    static func unreachable(_ name: String) -> String { "Couldn’t reach \(name). Check the address and your connection." }
    static func speaks(_ name: String, _ format: Format) -> String {
        "\(name) speaks the \(format == .openai ? "Responses" : "Messages") API, so \(format == .openai ? "Codex" : "Claude Code") will run it."
    }
    static func chatOnly(_ name: String) -> String {
        "\(name) only answers Chat Completions, which neither Claude Code nor Codex runs."
    }
    static func unknown(_ name: String) -> String {
        "Couldn’t tell which API \(name) speaks. Check the address and the model, or pick the API yourself."
    }
    static let newServerKey = "Paste the key for the new address. The old key is only sent to the server it was saved for."
    static let badAddress = "Use an https address, or http only to this Mac or your local network."
}

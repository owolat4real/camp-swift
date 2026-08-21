import Foundation

/// Thrown for any non-2xx CAMP API response, or a transport-level failure.
public struct CampError: Error, CustomStringConvertible {
    public let message: String
    public let status: Int

    public init(_ message: String, status: Int = 500) {
        self.message = message
        self.status = status
    }

    public var description: String { "CampError(status: \(status)): \(message)" }
}

/// One parsed SSE event from a streaming endpoint.
public typealias StreamEvent = [String: Any]

/// Official Swift SDK for CAMP — Career AI Model Platform, 7 career-native
/// model families behind a standard chat-completions/embeddings request
/// shape, plus live demo and media-generation endpoints.
///
/// ```swift
/// let client = CampClient(apiKey: "sk_live_your_key_here")
/// let resp = try await client.chatCompletions(messages: [["role": "user", "content": "..."]])
/// ```
public final class CampClient {
    private static let defaultBaseURL = "https://api.careerstudiomax.com/api/camp"

    private let apiKey: String
    private let baseURL: String
    private let session: URLSession

    public init(apiKey: String, baseURL: String = CampClient.defaultBaseURL, timeout: TimeInterval = 30) {
        self.apiKey = apiKey
        self.baseURL = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        self.session = URLSession(configuration: config)
    }

    /// Standard-format chat completions.
    ///
    /// `reasoning: true` raises the internal model's effort/complexity
    /// tier for this one call — useful for a genuinely hard question. Off
    /// by default, real added latency, no extra cost: it's still the same
    /// self-hosted model, just told to think harder — never escalates to
    /// an external provider.
    public func chatCompletions(model: String = "careerlm-base", messages: [[String: String]], maxTokens: Int = 4096, temperature: Double = 0.78, reasoning: Bool = false) async throws -> [String: Any] {
        try await post("/v1/chat/completions", body: ["model": model, "messages": messages, "max_tokens": maxTokens, "temperature": temperature, "reasoning": reasoning])
    }

    /// Same request shape as chatCompletions(), delivered as server-sent events.
    public func chatCompletionsStream(model: String = "careerlm-base", messages: [[String: String]], maxTokens: Int = 4096, temperature: Double = 0.78, reasoning: Bool = false, onEvent: @escaping (StreamEvent) -> Void) async throws {
        try await stream("/v1/chat/completions", body: ["model": model, "messages": messages, "max_tokens": maxTokens, "temperature": temperature, "reasoning": reasoning, "stream": true], onEvent: onEvent)
    }

    /// Standard-format embeddings.
    public func embeddings(input: [String], model: String = "careerembed-v1") async throws -> [String: Any] {
        try await post("/v1/embeddings", body: ["input": input, "model": model])
    }

    /// Lists available models across all 7 CAMP model families.
    public func models() async throws -> [String: Any] {
        try await get("/v1/models")
    }

    /// Structured scoring for CVs and other career content.
    public func score(content: String, type: String = "cv") async throws -> [String: Any] {
        try await post("/score", body: ["content": content, "type": type])
    }

    /// Simplified text embeddings.
    public func embed(texts: [String]) async throws -> [String: Any] {
        try await post("/embed", body: ["texts": texts])
    }

    /// Streaming, multi-step agentic task execution (ReAct-style: Think ->
    /// Act -> Result per step, up to 25 steps).
    public func agentStream(task: String, role: String? = nil, context: String? = nil, country: String? = nil, onEvent: @escaping (StreamEvent) -> Void) async throws {
        try await stream("/agent/stream", body: ["task": task, "role": role, "context": context, "country": country], onEvent: onEvent)
    }

    // MARK: - Internals

    private func makeRequest(method: String, path: String, body: [String: Any?]? = nil, streaming: Bool = false) throws -> URLRequest {
        guard let url = URL(string: baseURL + path) else {
            throw CampError("Invalid URL: \(baseURL)\(path)", status: 0)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("camp-swift/1.0.0", forHTTPHeaderField: "User-Agent")
        if streaming {
            req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let clean = body.compactMapValues { $0 }
            req.httpBody = try JSONSerialization.data(withJSONObject: clean)
        }
        return req
    }

    private func get(_ path: String) async throws -> [String: Any] {
        let req = try makeRequest(method: "GET", path: path)
        return try await execute(req)
    }

    private func post(_ path: String, body: [String: Any?] = [:]) async throws -> [String: Any] {
        let req = try makeRequest(method: "POST", path: path, body: body)
        return try await execute(req)
    }

    private func execute(_ req: URLRequest) async throws -> [String: Any] {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw CampError("Could not reach the CAMP API: \(error.localizedDescription)", status: 0)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

        if status >= 400 {
            var message = "Request failed"
            if let asObj = parsed["error"] as? [String: Any], let m = asObj["message"] as? String {
                message = m
            } else if let asStr = parsed["error"] as? String {
                message = asStr
            }
            throw CampError(message, status: status)
        }
        return parsed
    }

    /// Consumes an SSE endpoint (`data: {json}\n\n` per event, ends on
    /// connection close — no explicit sentinel), invoking onEvent once per
    /// parsed JSON event.
    private func stream(_ path: String, body: [String: Any?], onEvent: @escaping (StreamEvent) -> Void) async throws {
        let req = try makeRequest(method: "POST", path: path, body: body, streaming: true)

        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await session.bytes(for: req)
        } catch {
            throw CampError("Could not reach the CAMP API: \(error.localizedDescription)", status: 0)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status >= 400 {
            throw CampError("Stream request failed", status: status)
        }

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard !payload.isEmpty, let payloadData = payload.data(using: .utf8) else { continue }
            if let event = (try? JSONSerialization.jsonObject(with: payloadData)) as? StreamEvent {
                onEvent(event)
            }
        }
    }
}

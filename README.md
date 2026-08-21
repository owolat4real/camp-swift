# CAMP Swift SDK

Official Swift client for [CAMP — Career AI Model Platform](https://camp.careerstudiomax.com) — 7 career-native model families behind a standard chat-completions/embeddings request shape, plus live demo and media-generation endpoints.

## Install

Swift Package Manager — add to `Package.swift`:

```swift
.package(url: "https://github.com/owolat4real/camp-swift.git", from: "1.0.0")
```

## Quickstart

```swift
import Camp

let client = CampClient(apiKey: "sk_live_your_key_here")

let resp = try await client.chatCompletions(
    model: "careerlm-base",
    messages: [["role": "user", "content": "Write a cover letter opener for a Senior PM role"]]
)
print(resp["choices"] ?? [])
```

## What you can do

| Method | Description |
|---|---|
| `client.chatCompletions(messages:)` | Standard-format chat completions |
| `client.chatCompletionsStream(messages:onEvent:)` | Same, streamed |
| `client.embeddings(input:)` | Standard-format embeddings |
| `client.models()` | List available models |
| `client.score(content:type:)` | Structured scoring (CV, content) |
| `client.embed(texts:)` | Text embeddings (simplified) |
| `client.agentStream(task:onEvent:)` | Streaming agentic task execution |

## Deep reasoning

Pass `reasoning: true` to `chatCompletions()` to raise the internal model's effort/complexity tier for that one call — useful for a genuinely hard question where the default fast path isn't giving you enough depth. Off by default, real added latency per call, no extra cost (it's still the same self-hosted model, just told to think harder — never escalates to an external provider).

```swift
let resp = try await client.chatCompletions(
    model: "careerlm-base",
    messages: [["role": "user", "content": "Compare 3 career paths for a mid-level backend engineer, with tradeoffs"]],
    reasoning: true
)
```

## Streaming

```swift
try await client.chatCompletionsStream(messages: [["role": "user", "content": "Draft a resignation letter"]]) { event in
    if let text = event["text"] as? String { print(text, terminator: "") }
}
```

## Errors

All errors are `CampError` (`message`, `status`):

```swift
do {
    _ = try await client.score(content: cvText)
} catch let error as CampError {
    print(error.status, error.message)
}
```

Full endpoint reference: [camp.careerstudiomax.com/docs](https://camp.careerstudiomax.com/docs)

import Foundation
import Testing
@testable import KobeanEngramCore

@Suite("Providers Parsing and Local CLI Discovery")
struct ProviderParsingAndDiscoveryTests {

    @Test("SSE and NDJSON delta parsers extract streamed tokens for all API providers")
    func sseAndNDJSONDeltaParsing() {
        let openAILine = #"data: {"choices":[{"delta":{"content":"Hello "}}]}"#
        #expect(OpenAICompatibleClient.extractSSEDelta(from: openAILine) == "Hello ")
        #expect(OpenAICompatibleClient.extractSSEDelta(from: "data: [DONE]") == nil)

        let anthropicLine = #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"World"}}"#
        #expect(AnthropicClient.extractSSEDelta(from: anthropicLine) == "World")

        let geminiLine = #"data: {"candidates":[{"content":{"parts":[{"text":"Engram"}]}}]}"#
        #expect(GeminiAPIClient.extractSSEDelta(from: geminiLine) == "Engram")

        let ollamaLine = #"{"model":"gemma4","message":{"role":"assistant","content":"Local!"},"done":false}"#
        #expect(OllamaClient.extractNDJSONDelta(from: ollamaLine) == "Local!")
    }

    @Test("Local CLI invocation builders format flags, trust env, and ANSI stripping cleanly")
    func localCLIInvocationBuilders() {
        let geminiProvider = AIProviderConfig(name: "Gemini CLI", kind: .geminiCLI, model: "gemini-2.5-pro")
        let geminiInv = LocalCLIProviderClient.buildInvocation(
            provider: geminiProvider,
            executablePath: "/opt/homebrew/bin/gemini",
            combinedPrompt: "MEMORY BLOCK",
            userPrompt: "Summarize logbook"
        )
        #expect(geminiInv.arguments == ["--skip-trust", "-o", "text", "-m", "gemini-2.5-pro", "-p", "Summarize logbook"])
        #expect(geminiInv.stdinPayload == "MEMORY BLOCK")
        #expect(geminiInv.extraEnvironment["GEMINI_CLI_TRUST_WORKSPACE"] == "true")

        let agyProvider = AIProviderConfig(name: "Antigravity CLI", kind: .antigravityCLI, model: "gemini-4-neon-high")
        let agyInv = LocalCLIProviderClient.buildInvocation(
            provider: agyProvider,
            executablePath: "/Users/dev/.local/bin/agy",
            combinedPrompt: "MEMORY + PROMPT",
            userPrompt: "Hi"
        )
        #expect(agyInv.arguments == ["--output-format", "stream-json", "--disable-slash-commands", "--model", "gemini-4-neon-high", "-p", "MEMORY + PROMPT"])
        #expect(agyInv.stdinPayload == nil)
        #expect(agyInv.usesAntigravityStreamJSON)

        let toolActiveLine = #"{"event":"step_update","step_update":{"step_index":2,"state":"ACTIVE","step_type":"tool","tool_name":"read_file","tool_info":{"parameters":{"Path":"/Users/dev/Ceptra/APIStudioView.swift"}}}}"#
        #expect(LocalCLIProviderClient.parseAntigravityStreamJSONLine(toolActiveLine) == [.status("Step 2 · Running read_file (APIStudioView.swift)…")])

        let deltaLine = #"{"event":"step_update","step_update":{"step_index":5,"state":"ACTIVE","step_type":"agent_response","text_delta":"Hello!"}}"#
        #expect(LocalCLIProviderClient.parseAntigravityStreamJSONLine(deltaLine) == [.textDelta("Hello!")])

        let resultLine = #"{"event":"result","result":{"status":"SUCCESS","response":"Done!"}}"#
        #expect(LocalCLIProviderClient.parseAntigravityStreamJSONLine(resultLine) == [.finalResponse("Done!")])

        let claudeProvider = AIProviderConfig(name: "Claude CLI", kind: .claudeCLI, model: "sonnet")
        let claudeInv = LocalCLIProviderClient.buildInvocation(
            provider: claudeProvider,
            executablePath: "/usr/local/bin/claude",
            combinedPrompt: "FULL PROMPT",
            userPrompt: "Hi"
        )
        #expect(claudeInv.arguments == ["-p", "--model", "sonnet"])
        #expect(claudeInv.stdinPayload == "FULL PROMPT")

        let customProvider = AIProviderConfig(
            name: "Custom",
            kind: .customCLI,
            executablePath: "/usr/local/bin/myai",
            customCLIArguments: "--quiet --prompt \"{prompt}\""
        )
        let customInv = LocalCLIProviderClient.buildInvocation(
            provider: customProvider,
            executablePath: "/usr/local/bin/myai",
            combinedPrompt: "Hello AI",
            userPrompt: "Hello AI"
        )
        #expect(customInv.arguments == ["--quiet", "--prompt", "Hello AI"])
        #expect(customInv.stdinPayload == nil)

        let cleaned = LocalCLIProviderClient.stripANSIEscapes("\u{001B}[31mError:\u{001B}[0m untrusted dir")
        #expect(cleaned == "Error: untrusted dir")
    }

    @Test("Keychain secret store falls back to provider environment variables")
    func secretResolutionReadsEnvironmentFallback() {
        let store = KeychainSecretStore(service: "com.kobenguyent.KobeanEngram.tests.\(UUID().uuidString)")
        let provider = AIProviderConfig(id: "test-openai", name: "OpenAI", kind: .openAI)
        let resolved = store.resolveAPIKey(for: provider, environment: ["OPENAI_API_KEY": "sk-test-env"])
        #expect(resolved.key == "sk-test-env")
        #expect(resolved.source == .environment)
    }
}

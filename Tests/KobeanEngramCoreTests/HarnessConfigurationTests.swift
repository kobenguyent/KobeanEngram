import Foundation
import Testing
@testable import KobeanEngramCore

@Suite("Harness and LLM Configuration")
struct HarnessConfigurationTests {

    @Test("Legacy JSON decodes cleanly with default harness options and session overrides")
    func legacyJSONBackwardsCompatibility() throws {
        let legacyProviderJSON = """
        {
          "id": "provider-antigravity-cli",
          "name": "Antigravity CLI",
          "kind": "antigravity_cli",
          "baseURL": "",
          "model": "gemini-4-neon-high",
          "availableModels": ["default", "gemini-4-neon-high"],
          "executablePath": "/Users/dev/.local/bin/agy",
          "customCLIArguments": "",
          "isEnabled": true,
          "systemPromptOverride": ""
        }
        """
        let provider = try JSONDecoder().decode(AIProviderConfig.self, from: Data(legacyProviderJSON.utf8))
        #expect(provider.harness == ProviderHarnessOptions())
        #expect(provider.harness.usePersistentSession == true)
        #expect(provider.harness.disableSlashCommands == true)
        #expect(provider.harness.skipWorkspaceTrust == true)
        #expect(provider.harness.executionMode == .harnessDefault)
        #expect(provider.harness.reasoningEffort == .harnessDefault)

        let legacySettingsJSON = """
        {
          "vaultPath": "/tmp/vault",
          "githubRepository": "kobenguyent/KobeanEngram"
        }
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(legacySettingsJSON.utf8))
        #expect(settings.harnessDefaults.defaultProviderID == "")
        #expect(settings.harnessDefaults.antigravityIdleTimeoutMinutes == 15)
        #expect(settings.harnessDefaults.antigravityMaxIdleWorkers == 4)
        #expect(settings.harnessDefaults.autoSyncExternalConfigFile == true)
        #expect(!settings.harnessDefaults.presets.isEmpty)

        let legacySessionJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "Legacy",
          "createdAt": "2026-12-01T10:00:00Z",
          "updatedAt": "2026-12-01T10:00:00Z",
          "workingDirectory": "",
          "projectTag": "",
          "activeProviderID": "provider-ollama",
          "messages": []
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let session = try decoder.decode(ChatSession.self, from: Data(legacySessionJSON.utf8))
        #expect(session.activeModelOverride == nil)
        #expect(session.activePresetID == nil)
        #expect(session.sessionExecutionModeOverride == nil)
        #expect(session.sessionReasoningEffortOverride == nil)
    }

    @Test("Enum parsers and key-value parsers handle all aliases accurately")
    func enumAndKeyValueParsers() {
        #expect(HarnessExecutionMode.parse("plan") == .plan)
        #expect(HarnessExecutionMode.parse("accept-edits") == .acceptEdits)
        #expect(HarnessExecutionMode.parse("auto") == .auto)
        #expect(HarnessExecutionMode.parse("yolo") == .fullAccess)
        #expect(HarnessExecutionMode.parse("default") == .harnessDefault)
        #expect(HarnessExecutionMode.parse("unknown") == nil)

        #expect(ReasoningEffort.parse("none") == ReasoningEffort.none)
        #expect(ReasoningEffort.parse("minimal") == ReasoningEffort.none)
        #expect(ReasoningEffort.parse("low") == .low)
        #expect(ReasoningEffort.parse("med") == .medium)
        #expect(ReasoningEffort.parse("high") == .high)
        #expect(ReasoningEffort.parse("xhigh") == .xhigh)
        #expect(ReasoningEffort.parse("max") == .max)
        #expect(ReasoningEffort.parse("default") == .harnessDefault)
        #expect(ReasoningEffort.parse("invalid") == nil)

        let parsedEnv = ProviderHarnessOptions.parseKeyValueLines(
            "# comment\nFOO=bar=baz\n  API_MODE = fast \nINVALID_LINE\n",
            separator: "="
        )
        #expect(parsedEnv == ["FOO": "bar=baz", "API_MODE": "fast"])
        #expect(ProviderHarnessOptions.formatKeyValueLines(parsedEnv, separator: "=") == "API_MODE=fast\nFOO=bar=baz")
    }

    @Test("Applying presets and session overrides resolves effective provider without mutating base")
    func applyingPresetsAndSessionOverrides() {
        let base = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "gemini-4-neon-high",
            harness: ProviderHarnessOptions(executionMode: .harnessDefault, reasoningEffort: .medium)
        )
        let preset = HarnessPreset(
            id: "preset-plan",
            name: "Plan",
            providerID: "provider-antigravity-cli",
            model: "claude-opus-5-5-high",
            harness: ProviderHarnessOptions(executionMode: .plan, reasoningEffort: .xhigh, extraCLIArguments: "--no-server"),
            systemPromptOverride: "Be concise."
        )

        let effective = base.applying(
            preset: preset,
            modelOverride: "gemini-4-neon-xhigh",
            executionModeOverride: .acceptEdits,
            reasoningEffortOverride: nil
        )
        #expect(effective.model == "gemini-4-neon-xhigh")
        #expect(effective.harness.executionMode == .acceptEdits)
        #expect(effective.harness.reasoningEffort == .xhigh)
        #expect(effective.harness.extraCLIArguments == "--no-server")
        #expect(effective.systemPromptOverride == "Be concise.")
        // Base remains untouched
        #expect(base.model == "gemini-4-neon-high")
        #expect(base.harness.executionMode == .harnessDefault)
    }

    @Test("CLI invocation builders apply harness flags across all 7 CLI harnesses")
    func cliHarnessFlagsAcrossAllHarnesses() {
        // 1. Antigravity CLI (one-shot & persistent)
        let agy = AIProviderConfig(
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "claude-opus-5-5-high",
            harness: ProviderHarnessOptions(
                executionMode: .fullAccess,
                reasoningEffort: .xhigh,
                agentName: "architect",
                additionalDirectories: ["/tmp/shared"],
                extraCLIArguments: "--no-server",
                environmentVariables: ["AGY_TRACE": "1"],
                disableSlashCommands: false,
                timeoutSeconds: 90
            )
        )
        let agyOneShot = LocalCLIProviderClient.buildInvocation(
            provider: agy,
            executablePath: "/usr/local/bin/agy",
            combinedPrompt: "PROMPT",
            userPrompt: "PROMPT",
            conversationID: "cid-42"
        )
        #expect(agyOneShot.arguments == [
            "--output-format", "stream-json",
            "--mode", "auto", "--dangerously-skip-permissions",
            "--effort", "xhigh",
            "--agent", "architect",
            "--add-dir", "/tmp/shared",
            "--print-timeout", "90s",
            "--model", "claude-opus-5-5-high",
            "--conversation", "cid-42",
            "--no-server",
            "-p", "PROMPT"
        ])
        #expect(agyOneShot.extraEnvironment["AGY_TRACE"] == "1")

        let agyPersistent = LocalCLIProviderClient.buildAntigravityPersistentArguments(
            provider: agy,
            conversationID: "cid-42"
        )
        #expect(agyPersistent == [
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--mode", "auto", "--dangerously-skip-permissions",
            "--effort", "xhigh",
            "--agent", "architect",
            "--add-dir", "/tmp/shared",
            "--model", "claude-opus-5-5-high",
            "--conversation", "cid-42",
            "--no-server"
        ])
        let preview = LocalCLIProviderClient.commandPreview(for: agy)
        #expect(preview.contains("AGY_TRACE=1"))
        #expect(preview.contains("--mode auto"))
        #expect(preview.contains("--effort xhigh"))

        // 2. Gemini CLI
        let gemini = AIProviderConfig(
            name: "Gemini CLI",
            kind: .geminiCLI,
            model: "gemini-2.5-flash",
            harness: ProviderHarnessOptions(
                executionMode: .plan,
                extraCLIArguments: "--debug",
                sandboxEnabled: true,
                skipWorkspaceTrust: false
            )
        )
        let geminiInv = LocalCLIProviderClient.buildInvocation(
            provider: gemini,
            executablePath: "/opt/homebrew/bin/gemini",
            combinedPrompt: "CTX",
            userPrompt: "ASK"
        )
        #expect(geminiInv.arguments == ["--sandbox", "--approval-mode", "plan", "-o", "text", "-m", "gemini-2.5-flash", "--debug", "-p", "ASK"])
        #expect(geminiInv.extraEnvironment["GEMINI_CLI_TRUST_WORKSPACE"] == nil)

        // 3. Claude Code CLI
        let claude = AIProviderConfig(
            name: "Claude Code CLI",
            kind: .claudeCLI,
            model: "opus",
            harness: ProviderHarnessOptions(
                executionMode: .acceptEdits,
                reasoningEffort: .max,
                additionalDirectories: ["/tmp/docs"],
                extraCLIArguments: "--max-turns 6"
            )
        )
        let claudeInv = LocalCLIProviderClient.buildInvocation(
            provider: claude,
            executablePath: "/usr/local/bin/claude",
            combinedPrompt: "FULL",
            userPrompt: "FULL"
        )
        #expect(claudeInv.arguments == ["-p", "--model", "opus", "--permission-mode", "acceptEdits", "--effort", "max", "--add-dir", "/tmp/docs", "--max-turns", "6"])

        // 4. Codex CLI
        let codex = AIProviderConfig(
            name: "Codex CLI",
            kind: .codexCLI,
            model: "gpt-5.3-codex",
            harness: ProviderHarnessOptions(
                executionMode: .auto,
                reasoningEffort: .high
            )
        )
        let codexInv = LocalCLIProviderClient.buildInvocation(
            provider: codex,
            executablePath: "/usr/local/bin/codex",
            combinedPrompt: "DO IT",
            userPrompt: "DO IT"
        )
        #expect(codexInv.arguments == ["exec", "-m", "gpt-5.3-codex", "--full-auto", "-c", "model_reasoning_effort=high", "DO IT"])

        // 5. GitHub Copilot CLI (model + mode + agent + add-dir)
        let copilot = AIProviderConfig(
            name: "Copilot CLI",
            kind: .copilotCLI,
            model: "claude-sonnet-4.6",
            harness: ProviderHarnessOptions(
                executionMode: .fullAccess,
                agentName: "reviewer",
                additionalDirectories: ["/tmp/repo"]
            )
        )
        let copilotInv = LocalCLIProviderClient.buildInvocation(
            provider: copilot,
            executablePath: "/opt/homebrew/bin/copilot",
            combinedPrompt: "REVIEW",
            userPrompt: "REVIEW"
        )
        #expect(copilotInv.arguments == ["--model", "claude-sonnet-4.6", "--allow-all", "--no-ask-user", "--agent", "reviewer", "--add-dir", "/tmp/repo", "-p", "REVIEW"])

        // 6. OpenCode CLI (model + variant + agent)
        let opencode = AIProviderConfig(
            name: "OpenCode CLI",
            kind: .openCodeCLI,
            model: "opencode/deepseek-v4-flash-free",
            harness: ProviderHarnessOptions(
                reasoningEffort: .high,
                agentName: "coder"
            )
        )
        let opencodeInv = LocalCLIProviderClient.buildInvocation(
            provider: opencode,
            executablePath: "/opt/homebrew/bin/opencode",
            combinedPrompt: "BUILD",
            userPrompt: "BUILD"
        )
        #expect(opencodeInv.arguments == ["run", "-m", "opencode/deepseek-v4-flash-free", "--variant", "high", "--agent", "coder", "BUILD"])

        // 7. Custom CLI ({model} and {prompt} placeholders + extra flags)
        let custom = AIProviderConfig(
            name: "Custom",
            kind: .customCLI,
            model: "my-local-7b",
            executablePath: "/usr/local/bin/llm",
            customCLIArguments: "-m {model} -p \"{prompt}\"",
            harness: ProviderHarnessOptions(extraCLIArguments: "--no-stream")
        )
        let customInv = LocalCLIProviderClient.buildInvocation(
            provider: custom,
            executablePath: "/usr/local/bin/llm",
            combinedPrompt: "Hello",
            userPrompt: "Hello"
        )
        #expect(customInv.arguments == ["-m", "my-local-7b", "-p", "Hello", "--no-stream"])
    }

    @Test("API clients honor temperature, maxTokens, historyTurnLimit, and reasoning_effort")
    func apiRequestBodiesHonorHarnessOptions() {
        let history = (1...6).map { i in
            ChatMessage(role: i.isMultiple(of: 2) ? .assistant : .user, content: "msg-\(i)")
        }

        let openAIProvider = AIProviderConfig(
            name: "OpenAI",
            kind: .openAI,
            model: "o3-mini",
            harness: ProviderHarnessOptions(
                reasoningEffort: .high,
                historyTurnLimit: 2,
                temperature: 0.4,
                maxTokens: 2048
            )
        )
        let openAIBody = OpenAICompatibleClient.buildRequestBody(
            for: ProviderTurnRequest(
                provider: openAIProvider,
                apiKey: "sk-test",
                systemPrompt: "SYS",
                history: history,
                userPrompt: "NOW"
            )
        )
        #expect(openAIBody["temperature"] as? Double == 0.4)
        #expect(openAIBody["max_tokens"] as? Int == 2048)
        #expect(openAIBody["reasoning_effort"] as? String == "high")
        let msgs = openAIBody["messages"] as? [[String: String]]
        #expect(msgs?.count == 4) // system + last 2 history + user

        let anthropicProvider = AIProviderConfig(
            name: "Anthropic",
            kind: .anthropic,
            model: "claude-sonnet-4-5",
            harness: ProviderHarnessOptions(historyTurnLimit: 0, temperature: 0.25, maxTokens: 8192)
        )
        let anthropicBody = AnthropicClient.buildRequestBody(
            for: ProviderTurnRequest(
                provider: anthropicProvider,
                apiKey: "sk-ant",
                systemPrompt: "SYS",
                history: history,
                userPrompt: "NOW"
            )
        )
        #expect(anthropicBody["max_tokens"] as? Int == 8192)
        #expect(anthropicBody["temperature"] as? Double == 0.25)
        #expect((anthropicBody["messages"] as? [[String: String]])?.count == 1)

        let geminiProvider = AIProviderConfig(
            name: "Gemini",
            kind: .geminiAPI,
            model: "gemini-2.5-pro",
            harness: ProviderHarnessOptions(temperature: 0.6, maxTokens: 4096)
        )
        let geminiBody = GeminiAPIClient.buildRequestBody(
            for: ProviderTurnRequest(
                provider: geminiProvider,
                apiKey: "gk",
                systemPrompt: "SYS",
                history: [],
                userPrompt: "HI"
            )
        )
        let genCfg = geminiBody["generationConfig"] as? [String: Any]
        #expect(genCfg?["temperature"] as? Double == 0.6)
        #expect(genCfg?["maxOutputTokens"] as? Int == 4096)

        let ollamaProvider = AIProviderConfig(
            name: "Ollama",
            kind: .ollama,
            model: "gemma4:latest",
            harness: ProviderHarnessOptions(temperature: 0.2, maxTokens: 1024)
        )
        let ollamaBody = OllamaClient.buildRequestBody(
            for: ProviderTurnRequest(
                provider: ollamaProvider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "HI"
            )
        )
        let opts = ollamaBody["options"] as? [String: Any]
        #expect(opts?["temperature"] as? Double == 0.2)
        #expect(opts?["num_predict"] as? Int == 1024)
    }

    @Test("Dynamic model discovery parsers extract models for OpenCode, Copilot, OpenAI, Anthropic, and Gemini")
    func modelDiscoveryParsers() {
        let openCodeOut = """
        opencode/big-pickle
        opencode/deepseek-v4-flash-free
        opencode/mimo-v2.5-free
        """
        #expect(LocalProviderDetector.parseOpenCodeModelsOutput(openCodeOut) == [
            "default",
            "opencode/big-pickle",
            "opencode/deepseek-v4-flash-free",
            "opencode/mimo-v2.5-free"
        ])

        let copilotHelp = """
        Options:
          --model <model>   Set the AI model to use (choices:
                            "claude-sonnet-4.6", "gpt-5.3-codex",
                            "gemini-3-pro-preview")
          --yolo            Enable all permissions
        """
        #expect(LocalProviderDetector.parseCopilotHelpModels(copilotHelp) == [
            "default",
            "claude-sonnet-4.6",
            "gpt-5.3-codex",
            "gemini-3-pro-preview"
        ])

        let openAIModelsJSON = #"{"data":[{"id":"gpt-4.1"},{"id":"o3-mini"},{"id":"gpt-4.1"}]}"#
        #expect(OpenAICompatibleClient.parseModelsResponse(Data(openAIModelsJSON.utf8)) == ["gpt-4.1", "o3-mini"])

        let anthropicModelsJSON = #"{"data":[{"id":"claude-sonnet-4-5"},{"id":"claude-opus-4-1"}]}"#
        #expect(AnthropicClient.parseModelsResponse(Data(anthropicModelsJSON.utf8)) == ["claude-sonnet-4-5", "claude-opus-4-1"])

        let geminiModelsJSON = """
        {"models":[
          {"name":"models/gemini-2.5-pro","supportedGenerationMethods":["generateContent"]},
          {"name":"models/embedding-001","supportedGenerationMethods":["embedContent"]},
          {"name":"models/gemini-2.5-flash","supportedGenerationMethods":["generateContent"]}
        ]}
        """
        #expect(GeminiAPIClient.parseModelsResponse(Data(geminiModelsJSON.utf8)) == ["gemini-2.5-flash", "gemini-2.5-pro"])
    }

    @Test("AntigravityWorkerConfig detects harness option changes and triggers worker respawn")
    func antigravityWorkerConfigTracksHarnessSignature() {
        let h1 = ProviderHarnessOptions(executionMode: .plan, reasoningEffort: .medium)
        let h2 = ProviderHarnessOptions(executionMode: .acceptEdits, reasoningEffort: .medium)

        let c1 = AntigravityWorkerConfig(
            executablePath: "/usr/local/bin/agy",
            model: "gemini-4-neon-high",
            workingDirectory: "/tmp",
            conversationID: "cid-1",
            harnessSignature: h1.cliLaunchSignature
        )
        let c2 = AntigravityWorkerConfig(
            executablePath: "/usr/local/bin/agy",
            model: "gemini-4-neon-high",
            workingDirectory: "/tmp",
            conversationID: "cid-1",
            harnessSignature: h2.cliLaunchSignature
        )
        #expect(c1.matchesLiveWorker(c1) == true)
        #expect(c2.matchesLiveWorker(c1) == false)
    }

    @Test("Portable config.json round-trips defaults, presets, and custom harnesses without writing secrets")
    func portableConfigFileStoreRoundTrip() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kobeanengram-config-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let configPath = tmpDir.appendingPathComponent("config.json").path

        let settings = AppSettings(
            vaultPath: tmpDir.appendingPathComponent("vault").path,
            defaultWorkingDirectory: "/Users/dev/work",
            harnessDefaults: HarnessRoutingConfiguration(
                defaultProviderID: "provider-antigravity-cli",
                defaultModelOverride: "claude-opus-5-5-high",
                distillationProviderID: "provider-ollama",
                distillationModelOverride: "gemma4:latest",
                antigravityIdleTimeoutMinutes: 25,
                antigravityMaxIdleWorkers: 6,
                presets: [
                    HarnessPreset(
                        id: "preset-custom",
                        name: "Ultra Plan",
                        providerID: "provider-antigravity-cli",
                        model: "gemini-4-neon-xhigh",
                        harness: ProviderHarnessOptions(executionMode: .plan, reasoningEffort: .xhigh)
                    )
                ]
            )
        )

        var providers = AIProviderConfig.defaultProviders()
        if let idx = providers.firstIndex(where: { $0.id == "provider-antigravity-cli" }) {
            providers[idx].model = "claude-opus-5-5-high"
            providers[idx].harness.executionMode = .acceptEdits
            providers[idx].harness.reasoningEffort = .high
        }
        providers.append(AIProviderConfig(
            id: "custom-deepseek",
            name: "DeepSeek",
            kind: .customOpenAI,
            baseURL: "https://api.deepseek.com/v1",
            model: "deepseek-chat",
            harness: ProviderHarnessOptions(temperature: 0.3, maxTokens: 8192)
        ))

        let doc = EngramConfigFileStore.makeDocument(settings: settings, providers: providers)
        let writtenURL = try EngramConfigFileStore.write(document: doc, toPath: configPath)
        let rawText = try String(contentsOf: writtenURL, encoding: .utf8)
        #expect(!rawText.contains("apiKey"))
        #expect(rawText.contains("custom-deepseek"))
        #expect(rawText.contains("Ultra Plan"))

        let loaded = try EngramConfigFileStore.load(fromPath: configPath)
        #expect(loaded == doc)

        // Apply onto fresh defaults and verify merge preserves built-ins + applies custom harness & routing
        var targetSettings = AppSettings()
        var targetProviders = AIProviderConfig.defaultProviders()
        EngramConfigFileStore.apply(document: loaded, to: &targetSettings, providers: &targetProviders)

        #expect(targetSettings.vaultPath == settings.vaultPath)
        #expect(targetSettings.defaultWorkingDirectory == "/Users/dev/work")
        #expect(targetSettings.harnessDefaults.defaultProviderID == "provider-antigravity-cli")
        #expect(targetSettings.harnessDefaults.defaultModelOverride == "claude-opus-5-5-high")
        #expect(targetSettings.harnessDefaults.distillationProviderID == "provider-ollama")
        #expect(targetSettings.harnessDefaults.distillationModelOverride == "gemma4:latest")
        #expect(targetSettings.harnessDefaults.antigravityIdleTimeoutMinutes == 25)
        #expect(targetSettings.harnessDefaults.antigravityMaxIdleWorkers == 6)
        #expect(targetSettings.harnessDefaults.presets.count == 1)
        #expect(targetProviders.contains(where: { $0.id == "custom-deepseek" && $0.harness.temperature == 0.3 }))
        #expect(targetProviders.first(where: { $0.id == "provider-antigravity-cli" })?.harness.executionMode == .acceptEdits)
    }

    @Test("AntigravitySessionPool respawns with new harness flags while preserving conversation ID")
    func antigravityPoolRespawnsOnHarnessOptionChange() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kobeanengram-harness-pool-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let scriptURL = tmpDir.appendingPathComponent("fake-agy")
        let script = """
        #!/usr/bin/env python3
        import json, os, sys

        args = sys.argv[1:]
        cid = "conv-initial"
        if "--conversation" in args:
            idx = args.index("--conversation")
            if idx + 1 < len(args):
                cid = args[idx + 1]

        print(json.dumps({"event": "init", "init": {"conversation_id": cid}}), flush=True)
        for line in sys.stdin:
            line = line.strip()
            if not line:
                continue
            reply = f"pid={os.getpid()} cid={cid} args={' '.join(args)} env={os.environ.get('TEST_HARNESS_ENV', '')}"
            print(json.dumps({"event": "step_update", "step_update": {"step_index": 1, "state": "ACTIVE", "step_type": "agent_response", "text_delta": reply}}), flush=True)
            print(json.dumps({"event": "result", "result": {"conversation_id": cid, "status": "SUCCESS", "response": reply}}), flush=True)
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let pool = AntigravitySessionPool(idleTimeoutSeconds: 60, maxIdleWorkers: 2, initTimeoutSeconds: 10)
        defer { pool.shutdownAllSync() }

        let sessionID = UUID()
        var provider = AIProviderConfig(
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "gemini-4-neon-high",
            executablePath: scriptURL.path,
            harness: ProviderHarnessOptions(
                executionMode: .plan,
                reasoningEffort: .medium,
                environmentVariables: ["TEST_HARNESS_ENV": "alpha"]
            )
        )

        let r1 = try await pool.runTurn(
            sessionID: sessionID,
            provider: provider,
            executablePath: scriptURL.path,
            workingDirectory: tmpDir.path,
            savedConversationID: nil,
            bootstrapPrompt: "Turn 1",
            continuationPrompt: nil,
            onDelta: { _ in }
        )
        let pid1 = await pool.workerPID(for: sessionID)
        #expect(r1.contains("--mode plan"))
        #expect(r1.contains("--effort medium"))
        #expect(r1.contains("env=alpha"))

        // Adjust harness flags -> must respawn new PID with updated flags AND preserve conversation ID!
        provider.harness.executionMode = .acceptEdits
        provider.harness.reasoningEffort = .xhigh
        provider.harness.environmentVariables["TEST_HARNESS_ENV"] = "beta"

        let r2 = try await pool.runTurn(
            sessionID: sessionID,
            provider: provider,
            executablePath: scriptURL.path,
            workingDirectory: tmpDir.path,
            savedConversationID: "conv-initial",
            bootstrapPrompt: "Turn 2",
            continuationPrompt: "Turn 2",
            onDelta: { _ in }
        )
        let pid2 = await pool.workerPID(for: sessionID)
        #expect(pid1 != nil && pid2 != nil && pid1 != pid2)
        #expect(r2.contains("cid=conv-initial"))
        #expect(r2.contains("--mode accept-edits"))
        #expect(r2.contains("--effort xhigh"))
        #expect(r2.contains("env=beta"))
    }
}

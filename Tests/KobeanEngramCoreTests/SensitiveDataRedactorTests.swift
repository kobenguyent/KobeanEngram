import Foundation
import Testing
@testable import KobeanEngramCore

@Suite("Sensitive Data Redaction Before Persistence")
struct SensitiveDataRedactorTests {

    @Test("Redacts API keys, tokens, PEM private keys, JWTs, headers, and DB passwords")
    func redactsSecretsAndCredentials() {
        // Construct synthetic test tokens via concatenation so repo secret scanners don't flag test fixtures
        let fakeOpenAI = "sk-" + "proj-" + "AbCdEfGhIjKlMnOpQrStUvWxYz123456"
        let fakeAnthropic = "sk-" + "ant-" + "api03-1234567890abcdefABCDEF123456"
        let fakeGoogle = "AIza" + "SyDummyKeyForUnitTestsOnly1234567890A"
        let fakeGitHub = "ghp_" + "1234567890abcdefghijklmnopqrstuvwxyz"
        let fakeAWS = "AKIA" + "IOSFODNN7EXAMPLE"
        let fakeJWT = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
            + "eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IlRlc3QifQ."
            + "SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        let fakePEM = """
        -----BEGIN RSA PRIVATE KEY-----
        MIIEowIBAAKCAQEAtDummyKeyMaterialLineOne1234567890
        MIIEowIBAAKCAQEAtDummyKeyMaterialLineTwo0987654321
        -----END RSA PRIVATE KEY-----
        """

        let sample = """
        OpenAI: \(fakeOpenAI)
        Anthropic: \(fakeAnthropic)
        Google: \(fakeGoogle)
        GitHub: \(fakeGitHub)
        AWS: \(fakeAWS)
        JWT: \(fakeJWT)
        Authorization: Bearer my-super-secret-bearer-token-999
        DB_URL=postgres://appuser:Sup3rS3cretDBPass!@db.internal:5432/prod
        DB_PASSWORD="my secret phrase with spaces"
        client_secret: ultraSecretClientVal987
        curl --api-key cliSecretKey12345 https://api.example.com
        \(fakePEM)
        """

        let result = SensitiveDataRedactor.redact(sample)
        #expect(result.didRedact)
        #expect(result.totalRedactions >= 12)

        // None of the raw secrets may survive
        #expect(!result.redactedText.contains(fakeOpenAI))
        #expect(!result.redactedText.contains(fakeAnthropic))
        #expect(!result.redactedText.contains(fakeGoogle))
        #expect(!result.redactedText.contains(fakeGitHub))
        #expect(!result.redactedText.contains(fakeAWS))
        #expect(!result.redactedText.contains(fakeJWT))
        #expect(!result.redactedText.contains("my-super-secret-bearer-token-999"))
        #expect(!result.redactedText.contains("Sup3rS3cretDBPass!"))
        #expect(!result.redactedText.contains("my secret phrase with spaces"))
        #expect(!result.redactedText.contains("ultraSecretClientVal987"))
        #expect(!result.redactedText.contains("cliSecretKey12345"))
        #expect(!result.redactedText.contains("MIIEowIBAAKCAQEAtDummyKeyMaterial"))

        // Technical structure (keys, URL host/user) remains useful for AI recall
        #expect(result.redactedText.contains("postgres://appuser:[REDACTED:URL_PASSWORD]@db.internal:5432/prod"))
        #expect(result.redactedText.contains("[REDACTED:PRIVATE_KEY]"))
        #expect(result.redactedText.contains("[REDACTED:OPENAI_KEY]"))
        #expect(result.redactedText.contains("[REDACTED:ANTHROPIC_KEY]"))
        #expect(result.redactedText.contains("[REDACTED:GOOGLE_API_KEY]"))
        #expect(result.redactedText.contains("[REDACTED:GITHUB_TOKEN]"))
        #expect(result.redactedText.contains("[REDACTED:JWT]"))
    }

    @Test("Redacts PII (Luhn credit card, SSN, email, phone) without mangling code, dates, or git SSH remotes")
    func redactsPIIWithoutFalsePositives() {
        let validLuhnCard = "4532-0151-1283-0366" // Passes Luhn
        let nonLuhnID = "4532-0151-1283-0367"     // Fails Luhn (regular numeric ID)
        let sample = """
        Contact alice.dev@company.org or +1 (415) 555-0199.
        SSN: 123-45-6789
        Card: \(validLuhnCard)
        OrderRef: \(nonLuhnID)
        Remote: git@github.com:kobenguyent/KobeanEngram.git
        Release: v1.2.3 on 2026-12-14 at 12:23:38
        Config: max_tokens: 4096, tokenBudget: 2400, API_KEY=YOUR_API_KEY
        SecretCodename: ProjectAurora
        """

        let policy = RedactionPolicy(
            enabled: true,
            redactSecretsAndCredentials: true,
            redactPII: true,
            customBlockedTerms: ["ProjectAurora"]
        )
        let result = SensitiveDataRedactor.redact(sample, policy: policy)

        #expect(!result.redactedText.contains("alice.dev@company.org"))
        #expect(!result.redactedText.contains("555-0199"))
        #expect(!result.redactedText.contains("123-45-6789"))
        #expect(!result.redactedText.contains(validLuhnCard))
        #expect(!result.redactedText.contains("ProjectAurora"))

        // Non-sensitive developer context MUST remain intact
        #expect(result.redactedText.contains(nonLuhnID))
        #expect(result.redactedText.contains("git@github.com:kobenguyent/KobeanEngram.git"))
        #expect(result.redactedText.contains("v1.2.3 on 2026-12-14 at 12:23:38"))
        #expect(result.redactedText.contains("max_tokens: 4096"))
        #expect(result.redactedText.contains("YOUR_API_KEY"))
    }

    @Test("End-to-end vault writes never persist raw secrets across MEMORY.md, logbooks, topics, sessions, or bridge")
    func endToEndVaultPersistenceRedactsAllFiles() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngramRedactionTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = MarkdownVaultStore(rootURL: dir)
        try store.ensureVaultStructure()

        let fakeSecret = "sk-" + "proj-" + "EndToEndLeakCheck9876543210abcdef"
        let fakePassword = "TopSecretPassword!88"
        let fakeEmail = "founder@secretstartup.io"

        let userPrompt = "Always connect to postgres://admin:\(fakePassword)@db.prod.local/app using \(fakeSecret) and notify \(fakeEmail)."
        let assistantReply = """
        Decision: Configured database connection with \(fakeSecret).
        <engram_note type="Fact" tags="db">Admin contact is \(fakeEmail) with key \(fakeSecret)</engram_note>
        """

        let extracted = MemoryExtractor.extractFromTurn(
            userPrompt: userPrompt,
            assistantReply: assistantReply,
            projectTag: "prod"
        )
        for item in extracted {
            #expect(!item.content.contains(fakeSecret))
            #expect(!item.content.contains(fakePassword))
            #expect(!item.content.contains(fakeEmail))
        }

        // Write to every persistence surface
        _ = try store.appendCoreMemory(item: ExtractedMemoryItem(kind: .rule, content: "Use key \(fakeSecret) for \(fakeEmail)"))
        let session = ChatSession(
            title: "Debug \(fakeSecret)",
            messages: [
                ChatMessage(role: .user, content: userPrompt),
                ChatMessage(role: .assistant, content: assistantReply, providerName: "Claude", modelName: "sonnet")
            ]
        )
        let transcript = try store.saveSessionTranscriptWithRedaction(session)
        let logbook = try store.appendLogbookEntryWithRedaction(
            userPrompt: userPrompt,
            assistantReply: assistantReply,
            providerName: "Claude",
            modelName: "sonnet",
            projectTag: "prod",
            extractedItems: extracted,
            sessionTranscriptPath: transcript.relativePath,
            recalledPaths: ["MEMORY.md"]
        )
        #expect(logbook.redaction.didRedact)
        _ = try store.upsertTopicNote(
            topicTitle: "Production Access",
            bullets: ["- Fact: Connect with postgres://admin:\(fakePassword)@db.prod.local/app"]
        )

        let engine = TemporalRecallEngine()
        _ = try engine.rebuild(from: store)
        _ = try ExternalBridgeExporter.exportBridgeSnapshot(store: store, recallEngine: engine)

        // Scan EVERY file written under the vault directory — zero raw secrets may exist anywhere on disk!
        let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey])!
        var filesChecked = 0
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "md" else { continue }
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            filesChecked += 1
            #expect(!contents.contains(fakeSecret), "Secret leaked into \(fileURL.lastPathComponent)")
            #expect(!contents.contains(fakePassword), "Password leaked into \(fileURL.lastPathComponent)")
            #expect(!contents.contains(fakeEmail), "Email leaked into \(fileURL.lastPathComponent)")
        }
        #expect(filesChecked >= 5)
    }
}

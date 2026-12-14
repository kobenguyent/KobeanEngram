import Foundation

public enum RedactionCategory: String, Codable, CaseIterable, Sendable {
    case privateKey = "PRIVATE_KEY"
    case openAIKey = "OPENAI_KEY"
    case anthropicKey = "ANTHROPIC_KEY"
    case googleAPIKey = "GOOGLE_API_KEY"
    case openRouterKey = "OPENROUTER_KEY"
    case awsKey = "AWS_KEY"
    case githubToken = "GITHUB_TOKEN"
    case gitlabToken = "GITLAB_TOKEN"
    case slackToken = "SLACK_TOKEN"
    case stripeKey = "STRIPE_KEY"
    case providerToken = "API_TOKEN"
    case jwt = "JWT"
    case authHeader = "AUTH_HEADER"
    case urlPassword = "URL_PASSWORD"
    case genericSecret = "SECRET"
    case creditCard = "CREDIT_CARD"
    case ssn = "SSN"
    case email = "EMAIL"
    case phone = "PHONE"

    public var placeholder: String {
        "[REDACTED:\(rawValue)]"
    }

    public var displayName: String {
        switch self {
        case .privateKey: return "Private Key"
        case .openAIKey: return "OpenAI Key"
        case .anthropicKey: return "Anthropic Key"
        case .googleAPIKey: return "Google API Key"
        case .openRouterKey: return "OpenRouter Key"
        case .awsKey: return "AWS Key"
        case .githubToken: return "GitHub Token"
        case .gitlabToken: return "GitLab Token"
        case .slackToken: return "Slack Token"
        case .stripeKey: return "Stripe Key"
        case .providerToken: return "API Token"
        case .jwt: return "JWT"
        case .authHeader: return "Auth Header"
        case .urlPassword: return "URL Password"
        case .genericSecret: return "Secret / Password"
        case .creditCard: return "Credit Card"
        case .ssn: return "SSN"
        case .email: return "Email"
        case .phone: return "Phone Number"
        }
    }
}

public struct RedactionPolicy: Codable, Equatable, Sendable {
    /// Master switch for automatic redaction before persisting any memory/logbook/transcript.
    public var enabled: Bool
    /// Redact API keys, tokens, PEM private keys, JWTs, auth headers, DB passwords, and secret assignments.
    public var redactSecretsAndCredentials: Bool
    /// Redact PII: Luhn-verified credit cards, SSNs, email addresses, and phone numbers.
    public var redactPII: Bool
    /// Optional user-defined exact strings or keywords to always redact (e.g. internal project codenames).
    public var customBlockedTerms: [String]

    public init(
        enabled: Bool = true,
        redactSecretsAndCredentials: Bool = true,
        redactPII: Bool = true,
        customBlockedTerms: [String] = []
    ) {
        self.enabled = enabled
        self.redactSecretsAndCredentials = redactSecretsAndCredentials
        self.redactPII = redactPII
        self.customBlockedTerms = customBlockedTerms
    }
}

public struct RedactionFinding: Equatable, Hashable, Sendable {
    public let category: RedactionCategory
    public let count: Int

    public init(category: RedactionCategory, count: Int) {
        self.category = category
        self.count = count
    }
}

public struct RedactionResult: Equatable, Sendable {
    public let redactedText: String
    public let totalRedactions: Int
    public let findings: [RedactionFinding]

    public var didRedact: Bool { totalRedactions > 0 }

    public var summaryDescription: String {
        guard !findings.isEmpty else { return "" }
        return findings
            .map { "\($0.count) \($0.category.displayName)" }
            .joined(separator: ", ")
    }

    public init(redactedText: String, totalRedactions: Int, findings: [RedactionFinding]) {
        self.redactedText = redactedText
        self.totalRedactions = totalRedactions
        self.findings = findings
    }
}

/// Deterministic, offline sensitive-data redactor applied BEFORE persisting any text
/// to Markdown logbooks, `MEMORY.md`, `topics/*.md`, `sessions/*.md`, bridge snapshots, or session storage.
public enum SensitiveDataRedactor {

    public static func redact(_ input: String, policy: RedactionPolicy = RedactionPolicy()) -> RedactionResult {
        guard policy.enabled, !input.isEmpty else {
            return RedactionResult(redactedText: input, totalRedactions: 0, findings: [])
        }

        var text = input
        var counts: [RedactionCategory: Int] = [:]

        func applyWholeMatch(
            pattern: String,
            options: NSRegularExpression.Options = [],
            category: RedactionCategory,
            validator: ((String, Range<String.Index>, String) -> Bool)? = nil
        ) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex.matches(in: text, range: nsRange)
            guard !matches.isEmpty else { return }

            var replaced = 0
            for match in matches.reversed() {
                guard let range = Range(match.range, in: text) else { continue }
                let matched = String(text[range])
                if matched.contains("[REDACTED:") { continue }
                if let validator, !validator(matched, range, text) { continue }
                text.replaceSubrange(range, with: category.placeholder)
                replaced += 1
            }
            if replaced > 0 {
                counts[category, default: 0] += replaced
            }
        }

        func applyCaptureGroup(
            pattern: String,
            groupIndex: Int,
            options: NSRegularExpression.Options = [],
            category: RedactionCategory,
            validator: ((String) -> Bool)? = nil
        ) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex.matches(in: text, range: nsRange)
            guard !matches.isEmpty else { return }

            var replaced = 0
            for match in matches.reversed() {
                guard match.numberOfRanges > groupIndex,
                      let range = Range(match.range(at: groupIndex), in: text) else { continue }
                let value = String(text[range])
                if value.isEmpty || value.contains("[REDACTED:") || isBenignPlaceholder(value) {
                    continue
                }
                if let validator, !validator(value) {
                    continue
                }
                text.replaceSubrange(range, with: category.placeholder)
                replaced += 1
            }
            if replaced > 0 {
                counts[category, default: 0] += replaced
            }
        }

        // 1. Secrets, API keys, tokens, private keys, JWTs, DB passwords
        if policy.redactSecretsAndCredentials {
            // PEM Private Key blocks (multi-line)
            applyWholeMatch(
                pattern: #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"#,
                category: .privateKey
            )

            // Provider-specific high-confidence key prefixes (specific prefixes before generic sk-)
            applyWholeMatch(pattern: #"\bsk-ant-[A-Za-z0-9_-]{16,}\b"#, category: .anthropicKey)
            applyWholeMatch(pattern: #"\bsk-or-v1-[0-9a-fA-F]{24,}\b"#, category: .openRouterKey)
            applyWholeMatch(pattern: #"\bsk-(?:proj-|svcacct-|admin-)?[A-Za-z0-9_-]{20,}\b"#, category: .openAIKey)
            applyWholeMatch(pattern: #"\bAIza[0-9A-Za-z_-]{30,45}\b"#, category: .googleAPIKey)
            applyWholeMatch(pattern: #"\b(?:AKIA|ASIA|AIDA|AROA)[0-9A-Z]{16}\b"#, category: .awsKey)
            applyWholeMatch(pattern: #"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b"#, category: .githubToken)
            applyWholeMatch(pattern: #"\bgithub_pat_[A-Za-z0-9_]{22,}\b"#, category: .githubToken)
            applyWholeMatch(pattern: #"\bglpat-[A-Za-z0-9_-]{20,}\b"#, category: .gitlabToken)
            applyWholeMatch(pattern: #"\bxox[baprs]-[0-9A-Za-z-]{10,}\b"#, category: .slackToken)
            applyWholeMatch(pattern: #"https://hooks\.slack\.com/services/T[A-Z0-9]+/B[A-Z0-9]+/[A-Za-z0-9]+"#, category: .slackToken)
            applyWholeMatch(pattern: #"\b(?:sk|rk)_(?:live|test)_[0-9A-Za-z]{16,}\b"#, category: .stripeKey)
            applyWholeMatch(pattern: #"\b(?:hf|npm)_[A-Za-z0-9]{20,}\b"#, category: .providerToken)
            applyWholeMatch(pattern: #"\bpypi-[A-Za-z0-9_-]{30,}\b"#, category: .providerToken)
            applyWholeMatch(pattern: #"\bSG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}\b"#, category: .providerToken)

            // JSON Web Tokens (header.payload.signature)
            applyWholeMatch(
                pattern: #"\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"#,
                category: .jwt
            )

            // HTTP Authorization / API key headers (preserve header name, redact credential)
            applyCaptureGroup(
                pattern: #"(?i)\b(?:Authorization)\s*:\s*(?:Bearer|Basic|Token)\s+([^\s"'`,;]{8,})"#,
                groupIndex: 1,
                category: .authHeader
            )
            applyCaptureGroup(
                pattern: #"(?i)\b(?:x-api-key|x-goog-api-key|api-key|x-auth-token)\s*:\s*([^\s"'`,;]{8,})"#,
                groupIndex: 1,
                category: .authHeader
            )

            // URLs & DB connection strings with embedded passwords: scheme://user:PASSWORD@host
            applyCaptureGroup(
                pattern: #"\b(?:https?|postgres(?:ql)?|mysql|mariadb|mongodb(?:\+srv)?|redis|rediss|amqps?|ftp|sftp)://[^/\s:@]+:([^@\s/]+)@"#,
                groupIndex: 1,
                category: .urlPassword
            )

            let secretKeyNames = #"(?:[a-z0-9_-]*(?:password|passwd|pwd|secret|api[_-]?key|private[_-]?key|signing[_-]?key|encryption[_-]?key|master[_-]?key|aws_secret_access_key|(?:access|refresh|auth|bearer|api|bot|github|gitlab|slack|oauth|session|id|csrf|personal)[_-]?token))"#

            // Quoted key-value secret assignments (handles spaces inside quoted passwords/passphrases)
            applyCaptureGroup(
                pattern: "(?i)\\b\(secretKeyNames)[ \\t]*[\"']?[ \\t]*(?:=|:)[ \\t]*\"([^\"\\r\\n]{6,})\"",
                groupIndex: 1,
                category: .genericSecret
            )
            applyCaptureGroup(
                pattern: "(?i)\\b\(secretKeyNames)[ \\t]*[\"']?[ \\t]*(?:=|:)[ \\t]*'([^'\\r\\n]{6,})'",
                groupIndex: 1,
                category: .genericSecret
            )

            // Unquoted key-value secret assignments (.env, YAML, shell, logs)
            applyCaptureGroup(
                pattern: "(?i)\\b\(secretKeyNames)[ \\t]*(?:=|:)[ \\t]*([^\\s\"'`,;}\\])]{6,})",
                groupIndex: 1,
                category: .genericSecret
            )

            // Generic standalone `token = <high-entropy value>` (min 12 chars to avoid normal prose)
            applyCaptureGroup(
                pattern: #"(?i)\btoken[ \t]*["']?[ \t]*(?:=|:)[ \t]*["']?([A-Za-z0-9._+/=-]{12,})["']?"#,
                groupIndex: 1,
                category: .genericSecret
            )

            // CLI flags passing secrets (e.g. --password mypass, --api-key xyz, --token abc)
            applyCaptureGroup(
                pattern: #"(?i)(?:--(?:password|passwd|token|api-key|apikey|secret|client-secret))(?:=|\s+)["']?([^\s"'`]{6,})["']?"#,
                groupIndex: 1,
                category: .genericSecret
            )
        }

        // 2. Personally Identifiable & Financial Info (PII)
        if policy.redactPII {
            // Credit / Debit card numbers (13-19 digits, verified with Luhn checksum)
            applyCaptureGroup(
                pattern: #"(?<![A-Za-z0-9_-])((?:\d[ -]?){13,19})(?![A-Za-z0-9_-])"#,
                groupIndex: 1,
                category: .creditCard,
                validator: { candidate in
                    let digits = candidate.filter(\.isNumber)
                    guard digits.count >= 13 && digits.count <= 19 else { return false }
                    let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                    guard trimmed.first?.isNumber == true && trimmed.last?.isNumber == true else { return false }
                    return Self.passesLuhnCheck(digits)
                }
            )

            // US Social Security Numbers (###-##-####)
            applyWholeMatch(
                pattern: #"\b(?!000|666|9\d{2})\d{3}-(?!00)\d{2}-(?!0000)\d{4}\b"#,
                category: .ssn
            )

            // Email addresses (skip SSH git remotes like `git@github.com:org/repo` and `scheme://user@host`)
            applyWholeMatch(
                pattern: #"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b"#,
                category: .email,
                validator: { matched, range, fullText in
                    if matched.lowercased().hasPrefix("git@"),
                       range.upperBound < fullText.endIndex,
                       fullText[range.upperBound] == ":" {
                        return false
                    }
                    let prefixStart = fullText.index(range.lowerBound, offsetBy: -3, limitedBy: fullText.startIndex) ?? fullText.startIndex
                    if fullText[prefixStart..<range.lowerBound].contains("://") {
                        return false
                    }
                    return true
                }
            )

            // International / North American formatted phone numbers (strict format avoids dates, ports & semver)
            applyWholeMatch(
                pattern: #"(?<!\w)(?:\+\d{1,3}[-.\s](?:\(\d{1,4}\)|\d{1,4})[-.\s]\d{3,4}[-.\s]\d{3,4}|\(\d{3}\)\s?\d{3}-\d{4})(?!\w)"#,
                category: .phone
            )
        }

        // 3. Custom user-configured sensitive terms
        for rawTerm in policy.customBlockedTerms {
            let term = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
            guard term.count >= 3 else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: term)
            applyWholeMatch(pattern: escaped, options: [.caseInsensitive], category: .genericSecret)
        }

        let orderedFindings = RedactionCategory.allCases.compactMap { cat -> RedactionFinding? in
            guard let n = counts[cat], n > 0 else { return nil }
            return RedactionFinding(category: cat, count: n)
        }
        let total = orderedFindings.reduce(0) { $0 + $1.count }

        return RedactionResult(
            redactedText: text,
            totalRedactions: total,
            findings: orderedFindings
        )
    }

    public static func redactString(_ input: String, policy: RedactionPolicy = RedactionPolicy()) -> String {
        redact(input, policy: policy).redactedText
    }

    public static func mergeFindings(_ results: [RedactionResult]) -> RedactionResult {
        var counts: [RedactionCategory: Int] = [:]
        for res in results {
            for finding in res.findings {
                counts[finding.category, default: 0] += finding.count
            }
        }
        let ordered = RedactionCategory.allCases.compactMap { cat -> RedactionFinding? in
            guard let n = counts[cat], n > 0 else { return nil }
            return RedactionFinding(category: cat, count: n)
        }
        let total = ordered.reduce(0) { $0 + $1.count }
        return RedactionResult(redactedText: "", totalRedactions: total, findings: ordered)
    }

    /// Standard Luhn algorithm for validating credit/debit card numbers to prevent false positives on random IDs.
    public static func passesLuhnCheck(_ digitsOnly: String) -> Bool {
        let digits = digitsOnly.compactMap { Int(String($0)) }
        guard digits.count >= 13 && digits.count <= 19 else { return false }
        if Set(digits).count == 1 { return false }

        var sum = 0
        let reversed = digits.reversed()
        for (idx, digit) in reversed.enumerated() {
            if idx % 2 == 1 {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }

    private static func isBenignPlaceholder(_ value: String) -> Bool {
        let lower = value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>[]{}"))
        let safeValues: Set<String> = [
            "true", "false", "null", "nil", "none", "empty", "todo", "changeme",
            "placeholder", "example", "your_api_key", "your-api-key", "api_key",
            "redacted", "hidden", "masked", "optional", "required", "string", "env"
        ]
        if safeValues.contains(lower) { return true }
        if lower.hasPrefix("your_") || lower.hasPrefix("your-") || lower.hasPrefix("process.env.") || lower.hasPrefix("${") || lower.hasPrefix("$") {
            return true
        }
        return false
    }
}

import Foundation

/// Developer-aware tokenizer and Okapi BM25 index over Markdown `EngramChunk`s.
/// Handles camelCase, snake_case, kebab-case, file paths, `#tags`, `[[wikilinks]]`,
/// and exact technical symbols while weighting titles/headings/tags higher than body text.
public struct BM25Index: Sendable {
    public struct ScoredChunk: Sendable {
        public let chunk: EngramChunk
        public let score: Double
    }

    private struct IndexedDoc: Sendable {
        let chunk: EngramChunk
        let termFrequencies: [String: Double]
        let weightedLength: Double
    }

    private let docs: [IndexedDoc]
    private let documentFrequencies: [String: Int]
    private let avgDocLength: Double
    private let k1: Double
    private let b: Double

    public var count: Int { docs.count }

    public init(chunks: [EngramChunk], k1: Double = 1.5, b: Double = 0.75) {
        self.k1 = k1
        self.b = b

        var indexed: [IndexedDoc] = []
        indexed.reserveCapacity(chunks.count)
        var df: [String: Int] = [:]
        var totalLength: Double = 0

        for chunk in chunks {
            var tf: [String: Double] = [:]
            var len: Double = 0

            // Weighted multi-field indexing (title & tags carry stronger retrieval signal)
            func addField(_ text: String, weight: Double) {
                let tokens = Self.tokenize(text)
                for token in tokens {
                    tf[token, default: 0] += weight
                    len += weight
                }
            }

            addField(chunk.documentTitle, weight: 2.5)
            addField(chunk.sectionHeading, weight: 2.0)
            addField(chunk.tags.joined(separator: " "), weight: 2.2)
            addField(chunk.wikilinks.joined(separator: " "), weight: 2.0)
            addField(chunk.text, weight: 1.0)

            for term in tf.keys {
                df[term, default: 0] += 1
            }
            totalLength += len
            indexed.append(IndexedDoc(chunk: chunk, termFrequencies: tf, weightedLength: max(1.0, len)))
        }

        self.docs = indexed
        self.documentFrequencies = df
        self.avgDocLength = indexed.isEmpty ? 1.0 : max(1.0, totalLength / Double(indexed.count))
    }

    public func search(query: String, limit: Int = 25) -> [ScoredChunk] {
        let queryTokens = Self.tokenize(query)
        guard !queryTokens.isEmpty, !docs.isEmpty else { return [] }

        let uniqueQueryTerms = Array(Set(queryTokens))
        let n = Double(docs.count)
        var scored: [ScoredChunk] = []
        scored.reserveCapacity(min(docs.count, limit * 2))

        for doc in docs {
            var score = 0.0
            for term in uniqueQueryTerms {
                guard let tf = doc.termFrequencies[term], tf > 0 else { continue }
                let df = Double(documentFrequencies[term] ?? 0)
                // BM25+ style non-negative IDF so small vaults still score matches positively
                let idf = log(1.0 + (n - df + 0.5) / (df + 0.5))
                let denom = tf + k1 * (1.0 - b + b * (doc.weightedLength / avgDocLength))
                score += idf * ((tf * (k1 + 1.0)) / max(0.0001, denom))
            }
            if score > 0 {
                scored.append(ScoredChunk(chunk: doc.chunk, score: score))
            }
        }

        scored.sort { $0.score > $1.score }
        if scored.count > limit {
            return Array(scored.prefix(limit))
        }
        return scored
    }

    // MARK: - Technical Tokenizer

    public static func tokenize(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var tokens: [String] = []

        // Split on whitespace and common punctuation while preserving identifier structure first
        let rawParts = text.components(separatedBy: tokenSeparators)
        for raw in rawParts {
            let trimmed = raw.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard trimmed.count >= 2 else { continue }

            let lowerWhole = trimmed.lowercased()
            if !stopWords.contains(lowerWhole) {
                tokens.append(stem(lowerWhole))
            }

            // Also split camelCase / snake_case / kebab-case / dot.paths into subtokens
            let subTokens = splitCodeIdentifiers(trimmed)
            if subTokens.count > 1 {
                for sub in subTokens {
                    let s = sub.lowercased()
                    if s.count >= 2 && !stopWords.contains(s) {
                        tokens.append(stem(s))
                    }
                }
            }
        }
        return tokens
    }

    private static func splitCodeIdentifiers(_ token: String) -> [String] {
        // First split on _, -, /, .
        let rough = token.components(separatedBy: CharacterSet(charactersIn: "_-/.:"))
        var out: [String] = []
        for part in rough where !part.isEmpty {
            // Split camelCase boundaries (e.g. TemporalRecallEngine -> Temporal, Recall, Engine)
            var current = ""
            var prevWasLower = false
            for ch in part {
                if ch.isUppercase && prevWasLower && !current.isEmpty {
                    out.append(current)
                    current = String(ch)
                } else {
                    current.append(ch)
                }
                prevWasLower = ch.isLowercase || ch.isNumber
            }
            if !current.isEmpty { out.append(current) }
        }
        return out
    }

    private static func stem(_ word: String) -> String {
        guard word.count > 4 else { return word }
        if word.hasSuffix("ing") && word.count > 5 {
            return String(word.dropLast(3))
        }
        if word.hasSuffix("ies") && word.count > 4 {
            return String(word.dropLast(3)) + "y"
        }
        if word.hasSuffix("ed") && word.count > 4 {
            return String(word.dropLast(2))
        }
        if word.hasSuffix("es") && word.count > 4 && !word.hasSuffix("ses") {
            return String(word.dropLast(2))
        }
        if word.hasSuffix("s") && !word.hasSuffix("ss") && !word.hasSuffix("us") && !word.hasSuffix("is") {
            return String(word.dropLast(1))
        }
        return word
    }

    private static let tokenSeparators: CharacterSet = {
        var set = CharacterSet.whitespacesAndNewlines
        set.formUnion(CharacterSet(charactersIn: ",;!?()[]{}<>\"'`~=*+|\\"))
        return set
    }()

    private static let stopWords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "from", "have", "were", "been",
        "are", "was", "but", "not", "you", "your", "can", "will", "just", "into",
        "about", "what", "when", "where", "which", "who", "how", "why", "all", "any",
        "some", "more", "most", "other", "than", "then", "also", "very", "here", "there",
        "our", "their", "they", "them", "its", "has", "had", "did", "does", "done",
        "would", "could", "should", "please", "help", "want", "need", "like", "make"
    ]
}

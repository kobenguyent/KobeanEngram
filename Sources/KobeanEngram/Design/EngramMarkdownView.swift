import AppKit
import SwiftUI

// MARK: - Structured Markdown Renderer for Chat & Vault Preview

public struct EngramMarkdownView: View {
    @Environment(\.colorScheme) private var colorScheme
    let markdown: String
    var baseFontSize: CGFloat = 13.5
    var onWikilinkTap: ((String) -> Void)?

    public init(
        _ markdown: String,
        baseFontSize: CGFloat = 13.5,
        onWikilinkTap: ((String) -> Void)? = nil
    ) {
        self.markdown = markdown
        self.baseFontSize = baseFontSize
        self.onWikilinkTap = onWikilinkTap
    }

    public var body: some View {
        let blocks = MarkdownBlockParser.parse(markdown)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                render(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func render(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            let size: CGFloat = {
                switch level {
                case 1: return baseFontSize + 7
                case 2: return baseFontSize + 4
                case 3: return baseFontSize + 2
                default: return baseFontSize + 0.5
                }
            }()
            VStack(alignment: .leading, spacing: 4) {
                inlineText(text, font: .system(size: size, weight: level <= 2 ? .bold : .semibold))
                    .foregroundStyle(.primary)
                if level == 1 {
                    Rectangle()
                        .fill(EngramTheme.subtleBorder(colorScheme))
                        .frame(height: 1)
                }
            }
            .padding(.top, level == 1 ? 6 : 4)

        case .paragraph(let text):
            VStack(alignment: .leading, spacing: 6) {
                inlineText(text, font: .system(size: baseFontSize))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)

                let links = extractWikilinks(from: text)
                if !links.isEmpty, let onWikilinkTap {
                    wikilinkStrip(links, onTap: onWikilinkTap)
                }
            }

        case .codeBlock(let language, let code):
            MarkdownCodeBlockCard(language: language, code: code)

        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(EngramTheme.horizontalBrandGradient)
                    .frame(width: 3)
                inlineText(text, font: .system(size: baseFontSize - 0.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(EngramTheme.brandSapphire.opacity(colorScheme == .dark ? 0.09 : 0.055))
            )

        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle()
                            .fill(EngramTheme.brandSapphire.opacity(0.75))
                            .frame(width: 5, height: 5)
                            .offset(y: -2)
                        VStack(alignment: .leading, spacing: 4) {
                            inlineText(item, font: .system(size: baseFontSize))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                            let links = extractWikilinks(from: item)
                            if !links.isEmpty, let onWikilinkTap {
                                wikilinkStrip(links, onTap: onWikilinkTap)
                            }
                        }
                    }
                    .padding(.leading, 4)
                }
            }

        case .orderedList(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("\(idx + 1).")
                            .font(.system(size: baseFontSize - 1, weight: .semibold).monospacedDigit())
                            .foregroundStyle(EngramTheme.brandSapphire)
                            .frame(minWidth: 18, alignment: .trailing)
                        inlineText(item, font: .system(size: baseFontSize))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .divider:
            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func inlineText(_ raw: String, font: Font) -> some View {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: raw, options: options) {
            Text(attributed)
                .font(font)
                .textSelection(.enabled)
        } else {
            Text(raw)
                .font(font)
                .textSelection(.enabled)
        }
    }

    private func wikilinkStrip(_ links: [String], onTap: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(links, id: \.self) { link in
                    Button {
                        onTap(link)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "link")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(link)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(EngramTheme.brandViolet)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(EngramTheme.brandViolet.opacity(0.13), in: Capsule())
                        .overlay(Capsule().strokeBorder(EngramTheme.brandViolet.opacity(0.26), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .help("Open [[\(link)]] in Memory Vault")
                }
            }
        }
    }

    private func extractWikilinks(from text: String) -> [String] {
        guard text.contains("[[") else { return [] }
        let pattern = #"\[\[([^\[\]]+)\]\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var seen = Set<String>()
        var result: [String] = []
        for match in regex.matches(in: text, range: range) {
            guard match.numberOfRanges > 1,
                  let r = Range(match.range(at: 1), in: text) else { continue }
            let target = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty, seen.insert(target).inserted {
                result.append(target)
            }
        }
        return result
    }
}

// MARK: - Code Block Card

private struct MarkdownCodeBlockCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false
    let language: String
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle().fill(EngramTheme.coralRed.opacity(0.65)).frame(width: 7, height: 7)
                    Circle().fill(EngramTheme.warmAmber.opacity(0.65)).frame(width: 7, height: 7)
                    Circle().fill(EngramTheme.emerald.opacity(0.65)).frame(width: 7, height: 7)
                }

                Text(language.isEmpty ? "code" : language.lowercased())
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    withAnimation(.easeOut(duration: 0.15)) {
                        copied = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            copied = false
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                        Text(copied ? "Copied" : "Copy")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(copied ? EngramTheme.emerald : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        (copied ? EngramTheme.emerald.opacity(0.14) : EngramTheme.hoverFill(colorScheme)),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                colorScheme == .dark
                    ? Color.white.opacity(0.035)
                    : Color.black.opacity(0.03)
            )

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(EngramTheme.codeSurface(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Block Parser

private enum MarkdownBlock {
    case heading(level: Int, text: String)
    case paragraph(String)
    case codeBlock(language: String, code: String)
    case blockquote(String)
    case bulletList([String])
    case orderedList([String])
    case divider
}

private enum MarkdownBlockParser {
    static func parse(_ input: String) -> [MarkdownBlock] {
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Fenced code block
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                i += 1
                var codeLines: [String] = []
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.codeBlock(language: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // Horizontal rule
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                blocks.append(.divider)
                i += 1
                continue
            }

            // Heading (# .. ####)
            if let heading = parseHeading(trimmed) {
                blocks.append(heading)
                i += 1
                continue
            }

            // Blockquote
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let qTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    guard qTrim.hasPrefix(">") else { break }
                    var content = String(qTrim.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoteLines.append(content)
                    i += 1
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            // Unordered list
            if isBulletLine(trimmed) {
                var items: [String] = []
                while i < lines.count {
                    let bTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    guard isBulletLine(bTrim) else { break }
                    items.append(String(bTrim.dropFirst(2)).trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                blocks.append(.bulletList(items))
                continue
            }

            // Ordered list
            if let firstItem = parseOrderedItem(trimmed) {
                var items: [String] = [firstItem]
                i += 1
                while i < lines.count {
                    let oTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let nextItem = parseOrderedItem(oTrim) else { break }
                    items.append(nextItem)
                    i += 1
                }
                blocks.append(.orderedList(items))
                continue
            }

            // Paragraph (accumulate consecutive plain lines)
            var paraLines: [String] = []
            while i < lines.count {
                let pTrim = lines[i].trimmingCharacters(in: .whitespaces)
                if pTrim.isEmpty
                    || pTrim.hasPrefix("```")
                    || pTrim.hasPrefix(">")
                    || pTrim == "---" || pTrim == "***" || pTrim == "___"
                    || parseHeading(pTrim) != nil
                    || isBulletLine(pTrim)
                    || parseOrderedItem(pTrim) != nil {
                    break
                }
                paraLines.append(lines[i])
                i += 1
            }
            if !paraLines.isEmpty {
                blocks.append(.paragraph(paraLines.joined(separator: "\n")))
            }
        }

        return blocks
    }

    private static func parseHeading(_ trimmed: String) -> MarkdownBlock? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard (1...4).contains(level) else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.first == " " else { return nil }
        return .heading(level: level, text: String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
    }

    private static func isBulletLine(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ")
    }

    private static func parseOrderedItem(_ trimmed: String) -> String? {
        guard let dotIdx = trimmed.firstIndex(of: ".") else { return nil }
        let prefix = trimmed[..<dotIdx]
        guard !prefix.isEmpty, prefix.allSatisfy(\.isNumber) else { return nil }
        let afterDot = trimmed.index(after: dotIdx)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return nil }
        return String(trimmed[trimmed.index(after: afterDot)...]).trimmingCharacters(in: .whitespaces)
    }
}

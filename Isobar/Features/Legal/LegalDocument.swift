import Foundation

/// The not-medical-advice line, shown on the first onboarding page and in Settings.
enum Disclaimer {
    static let text = String(localized: "Isobar is not a medical device and does not provide medical advice. Talk to a doctor about your headaches.")
}

/// The privacy policy and terms, bundled as markdown and read in the app (there is no website yet).
enum LegalDocument: String, Identifiable {
    case privacy, terms

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privacy: String(localized: "Privacy Policy")
        case .terms: String(localized: "Terms of Use")
        }
    }

    /// The bundled markdown, or nil if it is missing from the bundle.
    var text: String? {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "md") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

/// Just enough markdown for the legal documents: `#`/`##` headings, `- ` bullets and
/// paragraphs (consecutive lines joined). Inline emphasis and links are left in the text.
enum LegalMarkdown {
    enum Block: Equatable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bullet(String)
    }

    static func blocks(_ markdown: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        for raw in markdown.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if let hashes = line.firstIndex(where: { $0 != "#" }), line.hasPrefix("#"),
                      line[hashes] == " " {
                flush()
                let level = line.distance(from: line.startIndex, to: hashes)
                blocks.append(.heading(level: level, text: String(line[hashes...]).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flush()
                blocks.append(.bullet(String(line.dropFirst(2))))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return blocks
    }
}

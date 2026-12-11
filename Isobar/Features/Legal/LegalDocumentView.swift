import SwiftUI

/// A bundled legal document, read in the app.
struct LegalDocumentView: View {
    let document: LegalDocument
    var showsDone = false

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let text = document.text {
                        ForEach(Array(LegalMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in
                            view(for: block)
                        }
                    } else {
                        Text("This document couldn't be opened.")
                            .foregroundStyle(Theme.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(document.title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("legalTitle")
            Spacer(minLength: 12)
            if showsDone {
                Button(String(localized: "Done")) { dismiss() }
                    .font(.body)
                    .foregroundStyle(Theme.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func view(for block: LegalMarkdown.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            // The document title is already the header.
            if level > 1 {
                Text(inline(text))
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)
            }
        case .paragraph(let text):
            Text(inline(text))
                .font(.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: "•")
                    .foregroundStyle(Theme.secondaryInk)
                    .accessibilityHidden(true)
                Text(inline(text))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.body)
        }
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

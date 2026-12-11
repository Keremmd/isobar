import SwiftUI
import SwiftData
import IsobarCore
import os

/// Logging in one tap: it opens on now and Moderate, so Save is all most entries need.
/// Time can move back up to 7 days; kind and note are optional.
struct LogHeadacheSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(RefreshCoordinator.self) private var coordinator

    @State private var opened: Date
    @State private var date: Date
    @State private var severity = 2
    @State private var kind: String?
    @State private var note = ""
    @State private var saved = false
    @State private var saveFailed = false
    @FocusState private var noteFocused: Bool

    private static let maxDaysBack = 7.0

    init() {
        let now = Date()
        _opened = State(initialValue: now)
        _date = State(initialValue: now)
        // Starts on the first kind chosen at onboarding, if any.
        _kind = State(initialValue: HistoryCopy.defaultKind(from: SnapshotStore.shared.headacheKinds))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                whenRow
                severityPicker
                kindPicker
                noteField
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { saveButton }
        .sensoryFeedback(.success, trigger: saved)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Log headache")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("logSheetTitle")
            Spacer(minLength: 12)
            Button(String(localized: "Cancel")) { dismiss() }
                .font(.body)
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
        }
    }

    private var whenRow: some View {
        panel {
            DatePicker(selection: $date, in: earliest...opened, displayedComponents: [.date, .hourAndMinute]) {
                Text("When")
                    .foregroundStyle(Theme.ink)
            }
            .tint(Theme.accent)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(minHeight: 54)
        }
    }

    private var severityPicker: some View {
        section(String(localized: "How bad")) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ForEach(1...3, id: \.self) { level in
                    chip(HistoryCopy.severityName(level), selected: severity == level, fill: true) {
                        severity = level
                    }
                    .accessibilityIdentifier("severity-\(level)")
                }
            }
        }
    }

    private var kindPicker: some View {
        section(String(localized: "Kind (optional)")) {
            FlowLayout(spacing: 8) {
                ForEach(HistoryCopy.kinds, id: \.self) { value in
                    chip(HistoryCopy.kindName(value), selected: kind == value, fill: false) {
                        kind = kind == value ? nil : value
                    }
                    .accessibilityIdentifier("kind-\(value)")
                }
            }
        }
    }

    private var noteField: some View {
        section(String(localized: "Note (optional)"), id: "noteHeading") {
            panel {
                // The system placeholder grey is about 2.5:1 on the panel; secondary ink reads.
                TextField(text: $note,
                          prompt: Text(String(localized: "Anything worth remembering")).foregroundStyle(Theme.secondaryInk),
                          axis: .vertical) {
                    Text(String(localized: "Note"))
                }
                    .lineLimit(2...5)
                    .focused($noteFocused)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .frame(minHeight: 54, alignment: .topLeading)
            }
        }
    }

    private var saveButton: some View {
        VStack(spacing: 10) {
            if saveFailed {
                Text("Couldn't save. Try again.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.color(for: .high))
                    .accessibilityIdentifier("saveError")
            }
            saveControl
        }
        .animation(nil, value: saveFailed)
    }

    private var saveControl: some View {
        Button(action: save) {
            Text("Save")
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("saveHeadache")
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .background {
            LinearGradient(stops: [.init(color: Theme.background.opacity(0), location: 0),
                                   .init(color: Theme.background, location: 0.4)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    // MARK: Pieces

    private var earliest: Date { opened.addingTimeInterval(-Self.maxDaysBack * 86_400) }

    private func section(_ title: String, id: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryInk)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id ?? "")
            content()
        }
    }

    private func panel(@ViewBuilder content: () -> some View) -> some View {
        content()
            .background(Theme.surface, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    /// A choice. The picked one gets a brass outline (and fill, for severity), a heavier weight
    /// and the selected trait, so it never rests on colour alone.
    private func chip(_ title: String, selected: Bool, fill: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected && fill ? Theme.onAccent : Theme.ink)
                .frame(minHeight: 48)
                .padding(.horizontal, 20)
                .background(selected && fill ? Theme.accent : Theme.surface, in: .capsule)
                .overlay(Capsule().strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 2 : 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Save

    private func save() {
        noteFocused = false
        let when = min(date, Date())
        let entry = HeadacheEntry(date: when, severity: severity, kind: kind,
                                  note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                  cell: SnapshotStore.shared.location?.cell)
        do {
            try HeadacheWriter.save(entry, in: modelContext)
        } catch {
            Self.log.error("Saving a headache failed: \(error.localizedDescription, privacy: .public)")
            saveFailed = true
            return
        }
        saveFailed = false
        saved.toggle()
        dismiss()
        let cell = entry.cell
        Task { [coordinator] in await coordinator.headacheLogged(at: when, cell: cell) }
    }

    private static let log = Logger(subsystem: "com.isobar.app", category: "log")
}

/// Chips that sit side by side while they fit and wrap to the next line when they don't.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews, width: bounds.width)
        for (subview, origin) in zip(subviews, result.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), origins)
    }
}

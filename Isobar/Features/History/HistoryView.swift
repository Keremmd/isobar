import SwiftUI
import SwiftData
import IsobarCore
import os

/// Logged headaches, newest first, each with the pressure change in the 24 hours before it.
/// Free users see the last 14 days; older rows wait behind "Unlock full history" and are
/// never deleted.
struct HistoryView: View {
    let unit: PressureUnit
    /// Opens the paywall, with where from: "insights" or "history".
    let onUpgrade: (String) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(RefreshCoordinator.self) private var coordinator
    @Environment(Store.self) private var store
    @Query(sort: \HeadacheEntry.date, order: .reverse) private var entries: [HeadacheEntry]
    @State private var drops: [UUID: Double] = [:]

    var body: some View {
        VStack(spacing: 0) {
            header
            list
        }
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task(id: loadKey) { loadDrops() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("History")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("historyTitle")
            Spacer(minLength: 12)
            Button(String(localized: "Done")) { dismiss() }
                .font(.body)
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 4)
    }

    private var list: some View {
        let now = Date()
        let cutoff = HistoryLimit.cutoff(now: now, isPro: store.isPro)
        let visible = entries.filter { cutoff == nil || $0.date >= cutoff! }
        let hidden = entries.count - visible.count
        return List {
            Section {
                InsightsCard(result: coordinator.thresholdResult, isPro: store.isPro, unit: unit, onUpgrade: { onUpgrade("insights") })
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if entries.isEmpty {
                empty
            } else {
                Section {
                    ForEach(visible) { entry in
                        row(entry)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) { delete(entry) } label: {
                                    Label(String(localized: "Delete"), systemImage: "trash")
                                }
                            }
                    }
                    if hidden > 0 { unlockRow(hidden: hidden) }
                }
                .listRowBackground(Theme.surface)
                .listRowSeparatorTint(Theme.hairline)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .listSectionSpacing(14)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "list.bullet.clipboard")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.secondaryInk)
                .accessibilityHidden(true)
            Text("No headaches logged yet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text("Log one from Today and Isobar will show the pressure change before it.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }

    // MARK: Rows

    private func row(_ entry: HeadacheEntry) -> some View {
        let change = HistoryCopy.change(drop: drops[entry.id], unit: unit)
        return VStack(alignment: .leading, spacing: 8) {
            Text(ClockFormat.string(entry.date, "EEE, MMM d · h:mm a", calendar: calendar))
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(tags(entry))
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryInk)
            if !entry.note.isEmpty {
                Text(entry.note)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(3)
            }
            HStack(spacing: 6) {
                Text("Last 24 h")
                    .foregroundStyle(Theme.secondaryInk)
                Text(verbatim: change)
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
            }
            .font(.footnote)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(entry, change: change))
        .accessibilityAction(named: String(localized: "Delete")) { delete(entry) }
    }

    private func tags(_ entry: HeadacheEntry) -> String {
        [HistoryCopy.severityName(entry.severity), entry.kind.map(HistoryCopy.kindName)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func accessibilityLabel(_ entry: HeadacheEntry, change: String) -> String {
        let when = ClockFormat.string(entry.date, "EEEE, MMMM d, h:mm a", calendar: calendar)
        var parts = [when, tags(entry)]
        if !entry.note.isEmpty { parts.append(entry.note) }
        parts.append(drops[entry.id] == nil
                     ? String(localized: "No pressure data for the 24 hours before")
                     : String(localized: "Pressure in the 24 hours before: \(change)"))
        return parts.joined(separator: ". ")
    }

    private func unlockRow(hidden: Int) -> some View {
        Button { onUpgrade("history") } label: {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Unlock full history")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Text(hidden == 1 ? String(localized: "1 older headache")
                                     : String(localized: "\(hidden) older headaches"))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryInk)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Data

    /// Reloads when entries change or a refresh brings new samples (a backfill after saving).
    private var loadKey: LoadKey { LoadKey(ids: entries.map(\.id), fetchedAt: coordinator.snapshot?.fetchedAt) }

    private struct LoadKey: Hashable {
        let ids: [UUID]
        let fetchedAt: Date?
    }

    private func loadDrops() {
        guard let oldest = entries.last?.date else { drops = [:]; return }
        let history = PressureHistory(context: modelContext)
        let from = PressureHistory.hour(oldest).addingTimeInterval(-PressureChange.window)
        guard let series = try? history.allSegments(from: from, to: Date()) else { return }
        drops = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            PressureChange.maxDrop(before: entry.date, in: series).map { (entry.id, $0) }
        })
    }

    private static let log = Logger(subsystem: "com.isobar.app", category: "history")

    private func delete(_ entry: HeadacheEntry) {
        do {
            try HeadacheWriter.delete(entry, in: modelContext)
        } catch {
            Self.log.error("Deleting a headache failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        Task { [coordinator] in await coordinator.headacheDeleted() }
    }
}

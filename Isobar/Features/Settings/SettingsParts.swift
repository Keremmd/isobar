import SwiftUI

/// A titled group of settings. `id` names the title ("section-<id>") for UI tests.
struct SettingsSection<Content: View>: View {
    let title: String
    let id: String
    @ViewBuilder let content: Content

    init(_ title: String, id: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.id = id
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryInk)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("section-\(id)")
            content
        }
    }
}

/// Rows on the raised surface.
struct SettingsPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

struct SettingsDivider: View {
    var body: some View {
        Divider()
            .overlay(Theme.hairline)
            .padding(.leading, 18)
    }
}

/// A choice. The picked one gets a brass outline, a heavier weight and the selected trait, so
/// it never rests on colour alone; a Pro-only one carries a lock.
struct SettingsChip: View {
    let title: String
    let selected: Bool
    var locked = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.body.weight(selected ? .semibold : .regular))
                    .foregroundStyle(Theme.ink)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 18)
            .background(Theme.background, in: .capsule)
            .overlay(Capsule().strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 2 : 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

import SwiftUI

extension Color {
    static let appPageBackground = Color(uiColor: .systemGroupedBackground)
    static let appCardBackground = Color(uiColor: .systemBackground)
    static let appNeutralPanelBackground = Color(uiColor: .secondarySystemGroupedBackground)
}

struct MetricCard: View {
    let title: String
    let value: String
    let subtitle: String
    var color: Color = .orange

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appCardBackground)
        )
    }
}

struct EventTypeBadge: View {
    let type: String

    var body: some View {
        Text(type)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(background)
            .foregroundStyle(.white)
            .clipShape(Capsule())
    }

    private var background: Color {
        switch type.lowercased() {
        case "pee":
            return .blue
        case "poo":
            return .brown
        case "accident":
            return .red
        case "litter clean":
            return .green
        default:
            return .gray
        }
    }
}

struct CapsuleMenuLabel: View {
    let title: String
    var width: CGFloat = 154

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 0)

            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: width, alignment: .leading)
        .background(
            Capsule(style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 1)
        )
    }
}

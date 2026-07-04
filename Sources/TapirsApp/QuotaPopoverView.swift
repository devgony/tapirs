import SwiftUI
import TapirsCore

struct QuotaPopoverView: View {
    @ObservedObject var store: QuotaStore
    let onRefresh: () -> Void
    let onSettings: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            mostConstrainedSection
            Divider()
            accountsSection
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 340)
    }

    private var header: some View {
        HStack {
            Text("Tapirs")
                .font(.headline)

            Spacer()

            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    private var mostConstrainedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Most constrained")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if let window = store.snapshot.mostConstrainedWindow {
                QuotaWindowRow(window: window, thresholds: store.config.thresholds, emphasized: true)
            } else {
                HStack {
                    Text("Unknown")
                    Spacer()
                    Text("--")
                        .monospacedDigit()
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(store.snapshot.accounts) { account in
                VStack(alignment: .leading, spacing: 5) {
                    Text(account.displayName)
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    ForEach(account.windows) { window in
                        QuotaWindowRow(
                            window: window,
                            thresholds: store.config.thresholds,
                            emphasized: false
                        )
                    }

                    if let errorMessage = account.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(lastRefreshText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button(action: onSettings) {
                Label("Settings", systemImage: "gearshape")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help("Settings")

            Button(action: onRefresh) {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help("Refresh")

            Button(action: onQuit) {
                Label("Quit", systemImage: "power")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help("Quit")
        }
    }

    private var lastRefreshText: String {
        guard let refreshedAt = store.snapshot.refreshedAt else {
            return "Last refresh --"
        }

        let age = RelativeTime.shortAge(since: refreshedAt)
        let stale = Date().timeIntervalSince(refreshedAt) > store.config.staleAfterSeconds
        return stale ? "Last refresh \(age) stale" : "Last refresh \(age)"
    }
}

private struct QuotaWindowRow: View {
    var window: QuotaWindowSample
    var thresholds: QuotaThresholds
    var emphasized: Bool

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)

            Text(label)
                .lineLimit(1)

            Spacer(minLength: 12)

            Text(remainingText)
                .monospacedDigit()
                .fontWeight(emphasized ? .semibold : .regular)

            Text(resetText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .trailing)
        }
        .font(emphasized ? .body : .subheadline)
        .padding(emphasized ? EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8) : EdgeInsets())
        .background(emphasized ? color.opacity(0.12) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: emphasized ? 6 : 0))
    }

    private var label: String {
        emphasized
            ? "\(window.accountDisplayName) \(window.kind.displayName)"
            : window.kind.displayName
    }

    private var remainingText: String {
        window.remainingPercent.map { "\($0)% left" } ?? "--"
    }

    private var resetText: String {
        guard let resetAt = window.resetAt else {
            return ""
        }

        return "resets \(ResetDateFormatter.string(from: resetAt))"
    }

    private var color: Color {
        switch window.level(thresholds: thresholds) {
        case .unknown:
            return .secondary
        case .normal:
            return .green
        case .warning:
            return .orange
        case .critical, .exhausted:
            return .red
        }
    }
}

private enum ResetDateFormatter {
    static func string(from date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current

        if calendar.isDate(date, inSameDayAs: now) {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: date)
        }

        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMM d")
        return formatter.string(from: date)
    }
}

private enum RelativeTime {
    static func shortAge(since date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))

        if seconds < 60 {
            return "\(seconds)s ago"
        }

        let minutes = seconds / 60
        if minutes < 60 {
            return "\(minutes)m ago"
        }

        let hours = minutes / 60
        if hours < 24 {
            return "\(hours)h ago"
        }

        return "\(hours / 24)d ago"
    }
}

import AppKit
import Observation
import SwiftUI
import UsageAICore

enum AccountsTab: String, CaseIterable, Identifiable {
    case accounts
    case preferences

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accounts: "Accounts"
        case .preferences: "Preferences"
        }
    }
}

@MainActor
@Observable
final class AppNavigationModel {
    var selectedTab: AccountsTab = .accounts
    var focusedProvider: AIProviderID? = nil
}

struct PopoverRootView: View {
    let store: UsageStore
    let navigation: AppNavigationModel
    let onOpenAccounts: (AccountsTab, AIProviderID?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PopoverHeaderView(
                lastUpdatedAt: store.lastUpdatedAt,
                isRefreshing: store.isRefreshing,
                needsAnySignIn: store.needsAnySignIn,
                onRefreshAll: {
                    Task { await store.refreshAll(forceLive: true) }
                },
                onOpenAccounts: {
                    onOpenAccounts(.accounts, nil)
                }
            )

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 10) {
                    ForEach(store.settings.enabledProviders) { providerID in
                        ProviderCardView(
                            snapshot: store.snapshot(for: providerID),
                            displayMode: store.settings.displayMode,
                            isRefreshing: store.refreshingProviders.contains(providerID),
                            onRefresh: {
                                Task { await store.refresh(provider: providerID, forceLive: true) }
                            },
                            onSignIn: {
                                onOpenAccounts(.accounts, providerID)
                            }
                        )
                    }

                    if store.settings.enabledProviders.isEmpty {
                        EmptyProvidersNoticeView {
                            onOpenAccounts(.accounts, nil)
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            PopoverFooterView(
                onOpenAccounts: { onOpenAccounts(.accounts, nil) },
                onOpenPreferences: { onOpenAccounts(.preferences, nil) },
                onQuit: { NSApplication.shared.terminate(nil) }
            )
        }
        .frame(width: 396, height: 540)
    }
}

struct PopoverHeaderView: View {
    let lastUpdatedAt: Date?
    let isRefreshing: Bool
    let needsAnySignIn: Bool
    let onRefreshAll: () -> Void
    let onOpenAccounts: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("UsageAI")
                    .font(.headline)
                Text(UsageFormatting.relativeUpdated(lastUpdatedAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: onOpenAccounts) {
                HStack(spacing: 4) {
                    Image(systemName: "person.crop.circle")
                    if needsAnySignIn {
                        Circle()
                            .fill(.orange)
                            .frame(width: 6, height: 6)
                    }
                }
            }
            .buttonStyle(.borderless)
            .help("Manage AI Accounts")

            Button(action: onRefreshAll) {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless)
            .disabled(isRefreshing)
            .help("Refresh all usage")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

struct ProviderCardView: View {
    let snapshot: ProviderSnapshot
    let displayMode: QuotaDisplayMode
    let isRefreshing: Bool
    let onRefresh: () -> Void
    let onSignIn: () -> Void

    @State private var showServiceTooltip: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProviderIconBadgeView(
                    provider: snapshot.provider,
                    containerSize: 28,
                    cornerRadius: 7
                )

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(snapshot.provider.displayName)
                            .font(.subheadline.weight(.semibold))
                        if let plan = snapshot.auth.planName, !plan.isEmpty {
                            Text(plan)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                        }
                    }

                    Text(subtitleText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if snapshot.auth.status == .connected {
                    Text(snapshot.source.badgeTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                }

                Button {
                    showServiceTooltip.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Show \(snapshot.provider.displayName) details")
                .popover(isPresented: $showServiceTooltip, arrowEdge: .trailing) {
                    ServiceDetailTooltipView(
                        snapshot: snapshot,
                        isRefreshing: isRefreshing,
                        onRefresh: onRefresh,
                        onManageAccount: {
                            showServiceTooltip = false
                            onSignIn()
                        }
                    )
                }

                Button(action: onRefresh) {
                    if isRefreshing {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                }
                .buttonStyle(.borderless)
                .disabled(isRefreshing)
                .help("Refresh \(snapshot.provider.displayName)")
            }

            if snapshot.auth.status == .signedOut || snapshot.auth.status == .cliMissing {
                HStack(spacing: 8) {
                    Image(systemName: snapshot.auth.status == .cliMissing ? "exclamationmark.triangle.fill" : "person.badge.key.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                    Text(snapshot.errorMessage ?? "Sign in required to fetch usage.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Sign In…", action: onSignIn)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(.vertical, 2)
            } else if snapshot.buckets.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let error = snapshot.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else if isRefreshing {
                        Text("Fetching live quota…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let note = snapshot.notes.first {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No quota limits reported yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(snapshot.buckets) { bucket in
                        QuotaBucketRowView(bucket: bucket, displayMode: displayMode)
                    }
                }
            }
        }
        .padding(12)
        .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
        )
    }

    private var subtitleText: String {
        if let account = snapshot.auth.accountLabel, !account.isEmpty {
            return "\(snapshot.provider.vendorSubtitle) · \(account)"
        }
        return snapshot.provider.vendorSubtitle
    }
}

struct ServiceDetailTooltipView: View {
    let snapshot: ProviderSnapshot
    let isRefreshing: Bool
    let onRefresh: () -> Void
    let onManageAccount: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProviderGlyphView(provider: snapshot.provider, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.provider.displayName)
                        .font(.headline)
                    Text(headerSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let version = snapshot.auth.cliVersion, !version.isEmpty {
                    Text(version)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Divider()

            if !snapshot.buckets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(snapshot.buckets) { bucket in
                        ServiceTooltipBucketRow(bucket: bucket)
                    }
                }
            } else if let error = snapshot.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Text("No quota buckets available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if snapshot.localStats != nil || !snapshot.notes.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    if let stats = snapshot.localStats {
                        Text("Local activity (\(stats.periodLabel)): \(stats.sessionCount) sessions" + (stats.totalTokens.map { " · \($0.formatted()) ctx tokens" } ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(snapshot.notes, id: \.self) { note in
                        Text(note)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button(action: onRefresh) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .disabled(isRefreshing)

                Button("Manage Account…", action: onManageAccount)
                    .controlSize(.small)

                Spacer()

                Link("Dashboard", destination: snapshot.provider.billingURL)
                    .font(.caption)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private var headerSubtitle: String {
        let parts = [snapshot.provider.vendorSubtitle, snapshot.auth.planName, snapshot.auth.accountLabel]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }
}

struct ServiceTooltipBucketRow: View {
    let bucket: QuotaBucket

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(bucket.groupName.map { "\($0) · \(bucket.label)" } ?? bucket.label)
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(bucket.remainingPercent)% left · \(bucket.usedPercent)% used")
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(bucket.severity.color)
            }

            if let exactReset = formattedExactReset {
                Text(exactReset)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let summary = UsageFormatting.resetSummary(date: bucket.resetDate, label: bucket.resetLabel) {
                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var formattedExactReset: String? {
        guard let date = bucket.resetDate else { return nil }
        let formatted = date.formatted(date: .abbreviated, time: .shortened)
        if let relative = UsageFormatting.resetSummary(date: date, label: bucket.resetLabel) {
            return "\(relative) (\(formatted))"
        }
        return "Resets \(formatted)"
    }
}

struct QuotaBucketRowView: View {
    let bucket: QuotaBucket
    let displayMode: QuotaDisplayMode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    if let groupName = bucket.groupName, !groupName.isEmpty {
                        Text(groupName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(bucket.label)
                        .font(.caption.weight(.medium))
                }

                Spacer()

                Text(percentText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(bucket.severity.color)
            }

            GeometryReader { geo in
                let fraction = displayMode == .remaining ? bucket.remainingFraction : bucket.usedFraction
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary)
                    Capsule()
                        .fill(bucket.severity.color)
                        .frame(width: max(3, geo.size.width * fraction))
                }
            }
            .frame(height: 6)

            if let resetText = UsageFormatting.resetSummary(date: bucket.resetDate, label: bucket.resetLabel) {
                Text(resetText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var percentText: String {
        switch displayMode {
        case .remaining: "\(bucket.remainingPercent)% left"
        case .used: "\(bucket.usedPercent)% used"
        }
    }
}

struct EmptyProvidersNoticeView: View {
    let onOpenAccounts: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("No AI services enabled")
                .font(.subheadline.weight(.medium))
            Text("Enable Antigravity, Claude, or Grok Build in Accounts to see your usage here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Accounts…", action: onOpenAccounts)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(16)
    }
}

struct PopoverFooterView: View {
    let onOpenAccounts: () -> Void
    let onOpenPreferences: () -> Void
    let onQuit: () -> Void

    var body: some View {
        HStack {
            Button("Accounts & Login…", action: onOpenAccounts)
                .buttonStyle(.borderless)
                .font(.caption)

            Text("·")
                .foregroundStyle(.tertiary)

            Button("Preferences…", action: onOpenPreferences)
                .buttonStyle(.borderless)
                .font(.caption)

            Spacer()

            Button("Quit", action: onQuit)
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

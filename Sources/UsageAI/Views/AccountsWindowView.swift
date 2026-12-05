import ServiceManagement
import SwiftUI
import UsageAICore

struct AccountsWindowView: View {
    @Bindable var store: UsageStore
    @Bindable var navigation: AppNavigationModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $navigation.selectedTab) {
                    ForEach(AccountsTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)

                Spacer()

                Button {
                    Task { await store.refreshAll(forceLive: true) }
                } label: {
                    Label("Refresh All", systemImage: "arrow.clockwise")
                }
                .disabled(store.isRefreshing)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            if navigation.selectedTab == .accounts {
                AccountsListPaneView(store: store, focusedProvider: navigation.focusedProvider)
            } else {
                PreferencesPaneView(store: store)
            }
        }
        .frame(minWidth: 560, minHeight: 480)
    }
}

struct AccountsListPaneView: View {
    let store: UsageStore
    let focusedProvider: AIProviderID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Select an AI service below to sign in, verify your connection, or customize its local CLI path. UsageAI runs locally using your official CLI tools and never stores your passwords or session secrets.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if let statusMessage = store.loginStatusMessage {
                    LoginStatusBannerView(
                        provider: store.activeLoginProvider,
                        message: statusMessage,
                        onVerify: {
                            if let provider = store.activeLoginProvider {
                                Task { await store.refresh(provider: provider, forceLive: true) }
                            } else {
                                Task { await store.refreshAll(forceLive: true) }
                            }
                        },
                        onDismiss: {
                            store.dismissLoginBanner()
                        }
                    )
                }

                ForEach(AIProviderID.allCases) { providerID in
                    AccountServiceCardView(
                        providerID: providerID,
                        snapshot: store.snapshot(for: providerID),
                        isEnabled: store.settings.isEnabled(providerID),
                        isFocused: focusedProvider == providerID,
                        isRefreshing: store.refreshingProviders.contains(providerID),
                        isSigningIn: store.activeLoginProvider == providerID,
                        customCLIPath: store.settings.customPath(for: providerID) ?? "",
                        claudeHookInstalled: store.claudeHookInstalled,
                        hookErrorMessage: store.hookErrorMessage,
                        onToggleEnabled: { enabled in
                            store.setProviderEnabled(providerID, enabled: enabled)
                        },
                        onSignIn: { openInTerminal in
                            store.beginSignIn(for: providerID, openInTerminal: openInTerminal)
                        },
                        onRefresh: {
                            Task { await store.refresh(provider: providerID, forceLive: true) }
                        },
                        onSaveCustomPath: { path in
                            store.setCustomCLIPath(path, for: providerID)
                        },
                        onToggleClaudeHook: { enabled in
                            store.toggleClaudeStatusHook(enabled)
                        }
                    )
                }
            }
            .padding(20)
        }
    }
}

struct LoginStatusBannerView: View {
    let provider: AIProviderID?
    let message: String
    let onVerify: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                if let provider {
                    Text("\(provider.displayName) Sign-In")
                        .font(.caption.weight(.semibold))
                }
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Verify", action: onVerify)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button("Dismiss", action: onDismiss)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(12)
        .background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.blue.opacity(0.3), lineWidth: 1)
        )
    }
}

struct AccountServiceCardView: View {
    let providerID: AIProviderID
    let snapshot: ProviderSnapshot
    let isEnabled: Bool
    let isFocused: Bool
    let isRefreshing: Bool
    let isSigningIn: Bool
    let customCLIPath: String
    let claudeHookInstalled: Bool
    let hookErrorMessage: String?
    let onToggleEnabled: (Bool) -> Void
    let onSignIn: (Bool) -> Void
    let onRefresh: () -> Void
    let onSaveCustomPath: (String) -> Void
    let onToggleClaudeHook: (Bool) -> Void

    @State private var draftCustomPath: String = ""
    @State private var showAdvanced: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ProviderIconBadgeView(
                    provider: providerID,
                    containerSize: 38,
                    cornerRadius: 9
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(providerID.displayName)
                            .font(.headline)
                        Text(providerID.vendorSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        StatusBadgePillView(status: snapshot.auth.status)
                    }

                    Text(accountDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("Enabled", isOn: Binding(
                    get: { isEnabled },
                    set: { onToggleEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            HStack(spacing: 8) {
                Button {
                    onSignIn(false)
                } label: {
                    Label(
                        snapshot.auth.status == .connected ? "Reconnect / Switch Account" : "Sign In to \(providerID.displayName)",
                        systemImage: "person.badge.key"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSigningIn || snapshot.auth.status == .cliMissing)

                if providerID != .antigravity {
                    Button("Sign In in Terminal") {
                        onSignIn(true)
                    }
                    .buttonStyle(.bordered)
                    .disabled(snapshot.auth.status == .cliMissing)
                }

                Button(action: onRefresh) {
                    if isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Verify", systemImage: "arrow.clockwise")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshing)

                Spacer()

                Link("Web Dashboard", destination: providerID.billingURL)
                    .font(.caption)
            }

            if providerID == .claude {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { claudeHookInstalled },
                        set: { onToggleClaudeHook($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Enable Claude Code Live Status Hook")
                                .font(.subheadline.weight(.medium))
                            Text("Writes live 5-hour & weekly rate limits during Claude Code turns to Application Support (preserves any existing statusLine command).")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let hookErrorMessage {
                        Text(hookErrorMessage)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.top, 2)
            }

            DisclosureGroup("CLI Path & Diagnostics", isExpanded: $showAdvanced) {
                VStack(alignment: .leading, spacing: 8) {
                    if let cliPath = snapshot.auth.cliPath {
                        Text("Detected CLI: \(cliPath)" + (snapshot.auth.cliVersion.map { " (\($0))" } ?? ""))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } else {
                        Text("Expected CLI binary: \(providerID.cliName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        TextField("Custom \(providerID.cliName) binary path (optional)", text: $draftCustomPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button("Apply") {
                            onSaveCustomPath(draftCustomPath)
                            onRefresh()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.top, 4)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isFocused ? providerID.accentColor : Color.secondary.opacity(0.25), lineWidth: isFocused ? 1.5 : 1)
        )
        .onAppear {
            draftCustomPath = customCLIPath
        }
    }

    private var accountDescription: String {
        switch snapshot.auth.status {
        case .connected:
            let parts = [snapshot.auth.accountLabel, snapshot.auth.planName].compactMap { $0 }.filter { !$0.isEmpty }
            return parts.isEmpty ? "Connected and ready" : parts.joined(separator: " · ")
        case .signedOut:
            return snapshot.errorMessage ?? "Not signed in"
        case .cliMissing:
            return snapshot.errorMessage ?? "CLI binary not found"
        case .unknown:
            return snapshot.errorMessage ?? "Status not checked yet"
        }
    }
}

struct StatusBadgePillView: View {
    let status: AuthStatus

    var body: some View {
        Text(label)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }

    private var label: String {
        switch status {
        case .connected: "Connected"
        case .signedOut: "Signed Out"
        case .cliMissing: "CLI Missing"
        case .unknown: "Unverified"
        }
    }

    private var color: Color {
        switch status {
        case .connected: .green
        case .signedOut: .orange
        case .cliMissing: .red
        case .unknown: .secondary
        }
    }
}

struct PreferencesPaneView: View {
    @Bindable var store: UsageStore
    @State private var launchAtLogin: Bool = false
    @State private var launchStatusNote: String? = nil

    var body: some View {
        Form {
            Section("Polling & Display") {
                Picker("Refresh Interval", selection: $store.settings.refreshIntervalMinutes) {
                    Text("Every 2 minutes").tag(2)
                    Text("Every 5 minutes").tag(5)
                    Text("Every 15 minutes").tag(15)
                    Text("Every 30 minutes").tag(30)
                    Text("Manual only").tag(0)
                }

                Picker("Quota Metric", selection: $store.settings.displayMode) {
                    ForEach(QuotaDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker("Menu Bar Style", selection: $store.settings.menuBarStyle) {
                    ForEach(MenuBarBadgeStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
            }

            Section("Alerts") {
                Toggle("Low-Quota macOS Notifications", isOn: $store.settings.notificationsEnabled)

                Picker("Alert Threshold", selection: $store.settings.lowQuotaThresholdPercent) {
                    Text("10% remaining").tag(10)
                    Text("15% remaining").tag(15)
                    Text("20% remaining").tag(20)
                    Text("25% remaining").tag(25)
                }
                .disabled(!store.settings.notificationsEnabled)
            }

            Section("System") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { enabled in updateLaunchAtLogin(enabled) }
                ))
                if let launchStatusNote {
                    Text(launchStatusNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if Bundle.main.bundleURL.pathExtension == "app" {
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchStatusNote = "Launch at Login requires running from UsageAI.app."
            launchAtLogin = false
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchStatusNote = nil
        } catch {
            launchStatusNote = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

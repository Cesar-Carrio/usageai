import AppKit
import Observation
import SwiftUI
import UsageAICore

@MainActor
final class StatusBarController: NSObject {
    private let store: UsageStore
    private let navigation: AppNavigationModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var accountsWindow: NSWindow?

    init(store: UsageStore, navigation: AppNavigationModel) {
        self.store = store
        self.navigation = navigation
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        configureStatusButton()
        configurePopover()
        startObservingStore()
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeading
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 396, height: 540)
        let rootView = PopoverRootView(
            store: store,
            navigation: navigation,
            onOpenAccounts: { [weak self] tab, focus in
                self?.openAccountsWindow(tab: tab, focus: focus)
            }
        )
        let controller = NSHostingController(rootView: rootView)
        controller.preferredContentSize = NSSize(width: 396, height: 540)
        popover.contentViewController = controller
    }

    private func startObservingStore() {
        withObservationTracking {
            _ = store.menuBarBadgeText
            _ = store.menuBarSeverity
            _ = store.settings.menuBarStyle
            _ = store.isRefreshing
            _ = store.hoverSummaryText
            updateStatusButton()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.startObservingStore()
            }
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }

        if store.isRefreshing {
            if let spinnerImage = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: "Refreshing UsageAI") {
                spinnerImage.isTemplate = true
                button.image = spinnerImage
            }
        } else if store.settings.menuBarStyle == .allProviders {
            button.image = nil
        } else {
            let dotColor: NSColor? = switch store.menuBarSeverity {
            case .warning: .systemOrange
            case .critical: .systemRed
            case .healthy, .unknown: nil
            }
            let iconProvider: AIProviderID
            if store.settings.menuBarStyle == .lowestPercent {
                iconProvider = tightestProvider() ?? .antigravity
            } else {
                iconProvider = .antigravity
            }
            button.image = StatusBarIconRenderer.image(
                for: iconProvider,
                size: 16,
                statusDot: dotColor,
                appearance: button.effectiveAppearance
            )
        }

        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        switch store.settings.menuBarStyle {
        case .iconOnly:
            button.attributedTitle = NSAttributedString(string: "")
        case .lowestPercent:
            if store.menuBarBadgeText.isEmpty {
                button.attributedTitle = NSAttributedString(string: "")
            } else {
                button.attributedTitle = NSAttributedString(
                    string: " \(store.menuBarBadgeText)",
                    attributes: [.font: font]
                )
            }
        case .allProviders:
            button.attributedTitle = buildAllProvidersTitle(font: font, appearance: button.effectiveAppearance)
        }

        button.toolTip = store.hoverSummaryText
    }

    private func tightestProvider() -> AIProviderID? {
        var bestID: AIProviderID?
        var lowestRemaining = Double.infinity
        for id in store.settings.enabledProviders {
            if let rem = store.snapshot(for: id).lowestRemainingFraction, rem < lowestRemaining {
                lowestRemaining = rem
                bestID = id
            }
        }
        return bestID
    }

    private func buildAllProvidersTitle(font: NSFont, appearance: NSAppearance) -> NSAttributedString {
        let attributed = NSMutableAttributedString()
        let enabled = store.settings.enabledProviders

        for (index, providerID) in enabled.enumerated() {
            if index > 0 {
                attributed.append(NSAttributedString(string: "   ", attributes: [.font: font]))
            }

            let snap = store.snapshot(for: providerID)
            let pctText: String
            if let rem = snap.lowestRemainingFraction {
                let pct = store.settings.displayMode == .remaining
                    ? Int((rem * 100.0).rounded())
                    : Int(((1.0 - rem) * 100.0).rounded())
                pctText = "\(pct)%"
            } else {
                pctText = "—"
            }

            let attachment = NSTextAttachment()
            let icon = StatusBarIconRenderer.image(for: providerID, size: 14, appearance: appearance)
            attachment.image = icon
            attachment.bounds = CGRect(x: 0, y: -2.5, width: 14, height: 14)
            attributed.append(NSAttributedString(attachment: attachment))
            attributed.append(NSAttributedString(string: " \(pctText)", attributes: [.font: font]))
        }

        return attributed
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }

        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        let isStale = store.lastUpdatedAt.map { Date().timeIntervalSince($0) > 60 } ?? true
        if !store.isRefreshing && isStale {
            Task { await store.refreshAll(forceLive: false) }
        }
    }

    func openAccountsWindow(tab: AccountsTab, focus: AIProviderID?) {
        if popover.isShown {
            popover.performClose(nil)
        }
        navigation.selectedTab = tab
        navigation.focusedProvider = focus

        if accountsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 560),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "AI Accounts & Preferences"
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 560, height: 480)
            window.contentViewController = NSHostingController(
                rootView: AccountsWindowView(store: store, navigation: navigation)
            )
            window.center()
            accountsWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        accountsWindow?.makeKeyAndOrderFront(nil)
        accountsWindow?.orderFrontRegardless()
    }
}

import AppKit
import Combine
import SwiftUI
import TapirsCore

@MainActor
final class StatusBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store: QuotaStore
    private let codexActivityMonitor = CodexActivityMonitor()
    private var codexTimer: Timer?
    private var fallbackTimer: Timer?
    private var settingsWindowController: SettingsWindowController?
    private var cancellables: Set<AnyCancellable> = []

    init(store: QuotaStore) {
        self.store = store
        super.init()
    }

    func start() {
        configureStatusItem()
        configurePopover()
        bindStore()
        scheduleRefreshTimers()
        startCodexActivityMonitor()
        store.refreshAtLaunch()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else {
            return
        }

        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityLabel("Tapirs quota status")
        updateStatusItem(snapshot: store.snapshot, config: store.config)
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 340, height: 430)
        popover.contentViewController = NSHostingController(
            rootView: QuotaPopoverView(
                store: store,
                onRefresh: { [weak store] in store?.manualRefresh() },
                onSettings: { [weak self] in self?.showSettings() },
                onQuit: { NSApp.terminate(nil) }
            )
        )
    }

    private func bindStore() {
        store.$snapshot
            .combineLatest(store.$config)
            .sink { [weak self] snapshot, config in
                self?.updateStatusItem(snapshot: snapshot, config: config)
            }
            .store(in: &cancellables)

        store.$config
            .sink { [weak self] _ in
                self?.scheduleRefreshTimers()
            }
            .store(in: &cancellables)
    }

    private func scheduleRefreshTimers() {
        codexTimer?.invalidate()
        fallbackTimer?.invalidate()

        codexTimer = Timer.scheduledTimer(
            timeInterval: 30,
            target: self,
            selector: #selector(codexRefreshTimerFired(_:)),
            userInfo: nil,
            repeats: true
        )

        fallbackTimer = Timer.scheduledTimer(
            timeInterval: max(
                TapirsConfig.defaultRefreshIntervalSeconds,
                store.config.refreshIntervalSeconds
            ),
            target: self,
            selector: #selector(fallbackRefreshTimerFired(_:)),
            userInfo: nil,
            repeats: true
        )
    }

    @objc
    private func codexRefreshTimerFired(_ timer: Timer) {
        store.scheduledCodexRefresh()
    }

    @objc
    private func fallbackRefreshTimerFired(_ timer: Timer) {
        store.scheduledFallbackRefresh()
    }

    private func startCodexActivityMonitor() {
        codexActivityMonitor.start { [weak store] in
            Task { @MainActor in
                store?.refreshAfterCodexActivity()
            }
        }
    }

    private func updateStatusItem(snapshot: QuotaSnapshot, config: TapirsConfig) {
        guard let button = statusItem.button else {
            return
        }

        let window = snapshot.trayWindow(selectedID: config.trayWindowID)
        let remaining = window?.remainingPercent
        let title = remaining.map { String(format: "%02d", $0) } ?? "--"
        let level = window?.level(thresholds: config.thresholds)
            ?? QuotaLevel.level(for: nil, thresholds: config.thresholds)
        let color = statusColor(for: level)
        let font = NSFont.monospacedDigitSystemFont(
            ofSize: NSFont.systemFontSize,
            weight: .semibold
        )

        button.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font,
                .foregroundColor: color
            ]
        )
        button.setAccessibilityValue(accessibilityValue(for: window, thresholds: config.thresholds))
    }

    private func statusColor(for level: QuotaLevel) -> NSColor {
        switch level {
        case .unknown, .normal:
            return .labelColor
        case .warning:
            return .systemOrange
        case .critical, .exhausted:
            return .systemRed
        }
    }

    private func accessibilityValue(for window: QuotaWindowSample?, thresholds: QuotaThresholds) -> String {
        guard let window,
              let remaining = window.remainingPercent else {
            return "Quota unknown"
        }

        let level = window.level(thresholds: thresholds).rawValue
        return "\(window.accountDisplayName) \(window.kind.displayName), \(remaining)% left, \(level)"
    }

    @objc
    private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else {
            return
        }

        if popover.isShown {
            popover.performClose(sender)
            return
        }

        store.refreshWhenPopoverOpens()

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(store: store)
        }

        settingsWindowController?.show()
    }
}

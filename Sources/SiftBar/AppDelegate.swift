import AppKit
import SiftBarCore
import SwiftUI
import UserNotifications

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var manageSievesWindow: NSWindow?

    let sieveManager = SieveManager.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if Bundle.main.bundleIdentifier != nil {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }

        setupStatusItem()
        setupPopover()

        Task { @MainActor in
            sieveManager.startRefreshTimer()
        }
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image = NSImage(
            systemSymbolName: "line.3.horizontal.decrease.circle",
            accessibilityDescription: "SiftBar"
        ) ?? NSImage(
            systemSymbolName: "line.3.horizontal.decrease",
            accessibilityDescription: "SiftBar"
        )
        button.action = #selector(togglePopover)
        button.target = self
    }

    // MARK: - Popover

    private func setupPopover() {
        popover = NSPopover()
        popover.contentSize = NSSize(width: 460, height: 580)
        popover.behavior = .transient

        let contentView = ContentView(
            onManageSieves: { [weak self] in
                self?.openManageSievesWindow()
            },
            onManageChannel: { [weak self] channelId in
                self?.openManageSievesWindow(channelId: channelId)
            }
        )
        .environmentObject(sieveManager)

        popover.contentViewController = NSHostingController(rootView: contentView)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            popover.performClose(nil)
            return
        }

        let staleThreshold = Date().addingTimeInterval(-5 * 60)
        if sieveManager.lastRefreshed == nil || sieveManager.lastRefreshed! < staleThreshold {
            Task { @MainActor in await sieveManager.fetchAll() }
        }

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Manage Sieves Window

    func openManageSievesWindow(channelId: UUID? = nil) {
        popover.performClose(nil)

        if manageSievesWindow == nil {
            let view = ManageSievesView(initialChannelId: channelId).environmentObject(sieveManager)
            let controller = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: controller)
            window.title = "SiftBar — Manage Channels & Jev Sieve"
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(NSSize(width: 720, height: 690))
            window.center()
            manageSievesWindow = window

            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.manageSievesWindow = nil
                }
            }
        } else if let channelId, let window = manageSievesWindow {
            let view = ManageSievesView(initialChannelId: channelId).environmentObject(sieveManager)
            window.contentViewController = NSHostingController(rootView: view)
        }

        manageSievesWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let urlString = response.notification.request.content.userInfo["url"] as? String {
            openFeedURL(urlString)
        } else {
            DispatchQueue.main.async { self.togglePopover() }
        }
        completionHandler()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

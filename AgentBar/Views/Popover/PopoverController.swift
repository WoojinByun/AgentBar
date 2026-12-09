import Cocoa
import SwiftUI

@MainActor
final class PopoverController {
    static let shared = PopoverController()

    private var popover: NSPopover?
    private var isShown = false
    private var outsideClickMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    /// Status item button the popover is anchored to.
    private weak var anchorButton: NSButton?
    /// Set while `hide()` closes the popover so the close is never vetoed.
    private var isClosingProgrammatically = false
    /// Uptime of the last close by an outside click, focus loss or transient close.
    private var lastAutoDismissUptime: TimeInterval?
    /// A toggle this soon after an automatic close belongs to the same click.
    static let reopenSuppressionWindow: TimeInterval = 0.75
    /// Injectable for tests.
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private init() {}

    func toggle(relativeTo button: NSButton, viewModel: UsageViewModel) {
        // On current macOS the status item lives outside the app: its mouse-down makes
        // AgentBar resign active and reaches the global monitor, which close the popover
        // before the button action runs on mouse-up. Without this the action reopened it.
        if !isShown, let dismissedAt = lastAutoDismissUptime {
            lastAutoDismissUptime = nil
            if uptime() - dismissedAt < Self.reopenSuppressionWindow { return }
        }
        lastAutoDismissUptime = nil
        if isShown {
            hide()
        } else {
            show(relativeTo: button, viewModel: viewModel)
        }
    }

    func show(relativeTo button: NSButton, viewModel: UsageViewModel) {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let hostingController = NSHostingController(
            rootView: DetailPopoverView(viewModel: viewModel)
        )
        // Let the popover follow the SwiftUI content height as services are added or removed.
        hostingController.sizingOptions = .preferredContentSize
        popover.contentViewController = hostingController
        popover.delegate = PopoverDelegateHandler.shared
        // An accessory app is not active when the status item is clicked, so
        // `.transient` alone never sees outside clicks. Activate first.
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        self.popover = popover
        anchorButton = button
        isShown = true
        installDismissMonitors()

        // Clear first responder so no button shows a focus ring on open.
        DispatchQueue.main.async {
            popover.contentViewController?.view.window?.makeFirstResponder(nil)
        }
    }

    func hide() {
        removeDismissMonitors()
        isClosingProgrammatically = true
        popover?.performClose(nil)
        isClosingProgrammatically = false
        popover = nil
        anchorButton = nil
        isShown = false
    }

    /// Closes without a user toggle and remembers when, so the click that caused it
    /// does not reopen the popover through the status item action.
    func autoDismiss() {
        guard isShown else { return }
        lastAutoDismissUptime = uptime()
        hide()
    }

    /// Asked by the popover before a `.transient` close. A mouse-down on the status item
    /// button must not close it there: the button's action follows on mouse-up, would see
    /// the popover closed and open it again (close + reopen animation). Vetoing lets the
    /// action toggle it closed instead.
    func shouldClosePopover(for event: NSEvent?) -> Bool {
        if isClosingProgrammatically { return true }
        guard let event, let anchorButton else { return true }
        return !Self.isMouseDown(event, inside: anchorButton)
    }

    static func isMouseDown(_ event: NSEvent, inside button: NSButton) -> Bool {
        guard [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type),
              let window = button.window,
              event.windowNumber == window.windowNumber else {
            return false
        }
        let point = button.convert(event.locationInWindow, from: nil)
        return button.bounds.contains(point)
    }

    /// Ignores close notifications from a popover that was already replaced.
    fileprivate func popoverDidClose(_ closedID: ObjectIdentifier?) {
        guard let popover, closedID == nil || closedID == ObjectIdentifier(popover) else { return }
        autoDismiss()
    }

    /// Closes the popover on clicks in other apps or when AgentBar loses focus.
    private func installDismissMonitors() {
        removeDismissMonitors()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { _ in
            Task { @MainActor in
                PopoverController.shared.autoDismiss()
            }
        }
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                PopoverController.shared.autoDismiss()
            }
        }
    }

    private func removeDismissMonitors() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
            self.resignActiveObserver = nil
        }
    }
}

// Simple delegate to track popover closure
@MainActor
private final class PopoverDelegateHandler: NSObject, NSPopoverDelegate {
    static let shared = PopoverDelegateHandler()

    nonisolated func popoverShouldClose(_ popover: NSPopover) -> Bool {
        MainActor.assumeIsolated {
            PopoverController.shared.shouldClosePopover(for: NSApp.currentEvent)
        }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        let closedID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
        Task { @MainActor in
            PopoverController.shared.popoverDidClose(closedID)
        }
    }
}

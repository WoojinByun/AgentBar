import XCTest
import AppKit
import SwiftUI
@testable import AgentBar

@MainActor
final class PopoverControllerTests: XCTestCase {
    func testShowSetsShownStateAndConfiguresPopover() {
        let viewModel = UsageViewModel(providers: [])
        let (window, button) = makeButtonWindow()

        PopoverController.shared.show(relativeTo: button, viewModel: viewModel)

        let state = currentPopoverState()
        XCTAssertTrue(state.isShown)
        XCTAssertNotNil(state.popover)
        XCTAssertEqual(state.popover?.behavior, .transient)
        XCTAssertTrue(state.popover?.animates ?? false)
        let hostingController = state.popover?.contentViewController as? NSHostingController<DetailPopoverView>
        XCTAssertNotNil(hostingController)
        XCTAssertEqual(
            hostingController?.sizingOptions,
            .preferredContentSize,
            "Expected the popover to follow the SwiftUI content size instead of a fixed size."
        )

        PopoverController.shared.hide()
        withExtendedLifetime(window) {}
    }

    func testToggleShowsThenHides() {
        let viewModel = UsageViewModel(providers: [])
        let (window, button) = makeButtonWindow()

        PopoverController.shared.toggle(relativeTo: button, viewModel: viewModel)
        XCTAssertTrue(currentPopoverState().isShown)

        PopoverController.shared.toggle(relativeTo: button, viewModel: viewModel)
        XCTAssertFalse(currentPopoverState().isShown)
        XCTAssertNil(currentPopoverState().popover)

        PopoverController.shared.hide()
        withExtendedLifetime(window) {}
    }

    func testMouseDownOnAnchorButtonDoesNotCloseTransientPopover() throws {
        let viewModel = UsageViewModel(providers: [])
        let (window, button) = makeButtonWindow(deferred: false)
        PopoverController.shared.show(relativeTo: button, viewModel: viewModel)

        let onButton = try XCTUnwrap(mouseEvent(.leftMouseDown, at: NSPoint(x: 100, y: 56), in: window))
        let elsewhere = try XCTUnwrap(mouseEvent(.leftMouseDown, at: NSPoint(x: 5, y: 5), in: window))
        let mouseUpOnButton = try XCTUnwrap(mouseEvent(.leftMouseUp, at: NSPoint(x: 100, y: 56), in: window))

        XCTAssertTrue(PopoverController.isMouseDown(onButton, inside: button))
        XCTAssertFalse(
            PopoverController.shared.shouldClosePopover(for: onButton),
            "a status item click must leave closing to the button action (toggle)"
        )
        XCTAssertTrue(PopoverController.shared.shouldClosePopover(for: elsewhere))
        XCTAssertTrue(PopoverController.shared.shouldClosePopover(for: mouseUpOnButton))
        XCTAssertTrue(PopoverController.shared.shouldClosePopover(for: nil))

        // The button action then toggles the popover closed instead of reopening it.
        PopoverController.shared.toggle(relativeTo: button, viewModel: viewModel)
        XCTAssertFalse(currentPopoverState().isShown)
        XCTAssertNil(currentPopoverState().popover)

        PopoverController.shared.hide()
        withExtendedLifetime(window) {}
    }

    func testStatusItemClickThatAutoDismissedDoesNotReopen() {
        let viewModel = UsageViewModel(providers: [])
        let (window, button) = makeButtonWindow()
        var now: TimeInterval = 1_000
        let originalUptime = PopoverController.shared.uptime
        PopoverController.shared.uptime = { now }
        defer { PopoverController.shared.uptime = originalUptime }

        PopoverController.shared.toggle(relativeTo: button, viewModel: viewModel)
        XCTAssertTrue(currentPopoverState().isShown)

        // Status item mouse-down: focus loss / global monitor close it, then the
        // button action arrives on mouse-up and must not reopen it.
        PopoverController.shared.autoDismiss()
        now += 0.2
        PopoverController.shared.toggle(relativeTo: button, viewModel: viewModel)
        XCTAssertFalse(currentPopoverState().isShown, "the closing click must not reopen the popover")

        // The next click opens it normally.
        now += 0.1
        PopoverController.shared.toggle(relativeTo: button, viewModel: viewModel)
        XCTAssertTrue(currentPopoverState().isShown)

        // An outside click long before the next status item click does not block opening.
        PopoverController.shared.autoDismiss()
        now += 5
        PopoverController.shared.toggle(relativeTo: button, viewModel: viewModel)
        XCTAssertTrue(currentPopoverState().isShown)

        PopoverController.shared.hide()
        withExtendedLifetime(window) {}
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )
    }

    private func makeButtonWindow(deferred: Bool = true) -> (NSWindow, NSButton) {
        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 120))
        let button = NSButton(title: "Toggle", target: nil, action: nil)
        button.frame = NSRect(x: 40, y: 40, width: 120, height: 32)
        contentView.addSubview(button)

        let window = NSWindow(
            contentRect: contentView.frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: deferred
        )
        window.contentView = contentView
        window.layoutIfNeeded()
        contentView.layoutSubtreeIfNeeded()
        return (window, button)
    }

    private func currentPopoverState() -> (popover: NSPopover?, isShown: Bool) {
        let mirror = Mirror(reflecting: PopoverController.shared)
        var popover: NSPopover?
        var isShown = false

        for child in mirror.children {
            if child.label == "popover" {
                popover = child.value as? NSPopover
            }
            if child.label == "isShown", let value = child.value as? Bool {
                isShown = value
            }
        }

        return (popover, isShown)
    }
}

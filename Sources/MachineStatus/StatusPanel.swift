import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Sits in the bottom right corner above other windows. Takes the keyboard when it opens, while the app you work in
/// stays active and gets the keyboard back when it closes.
final class StatusPanel: NSPanel {
  private static let margin: CGFloat = 16
  private let fleet: Fleet
  private var area = NSRect.zero
  private var contentHeight: CGFloat = 200
  override var canBecomeKey: Bool { true }

  init(fleet: Fleet) {
    self.fleet = fleet
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: FleetView.width, height: contentHeight),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    title = "Machine Status"
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .floating
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let host = ClickThroughHost(
      rootView: FleetView(fleet: fleet) { [weak self] height in
        self?.contentHeight = height
        self?.place()
      })
    host.sizingOptions = []
    contentView = host
  }

  func toggle() { if isVisible { hide() } else { show() } }

  func show() {
    let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    area = screen?.visibleFrame ?? .zero
    fleet.start()
    place()
    if NSApp.isHidden { NSApp.unhideWithoutActivation() }
    orderFrontRegardless()
    makeKey()
  }

  func hide() {
    fleet.stop()
    orderOut(nil)
    // Opening the app from Finder makes it active. Hand that back.
    if NSApp.isActive { NSApp.hide(nil) }
  }

  /// Grows upwards from the corner.
  private func place() {
    let height = min(contentHeight, area.height - 2 * Self.margin)
    guard height > 0 else { return }
    setFrame(
      NSRect(
        x: area.maxX - FleetView.width - Self.margin, y: area.minY + Self.margin,
        width: FleetView.width, height: height), display: true)
    invalidateShadow()
  }

  override func keyDown(with event: NSEvent) {
    let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch (Int(event.keyCode), mods) {
    case (kVK_Escape, []), (kVK_ANSI_Q, []): hide()
    default: super.keyDown(with: event)
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command), Int(event.keyCode) == kVK_ANSI_Q {
      NSApp.terminate(nil)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}

/// Without this the first click would only select the panel.
private final class ClickThroughHost: NSHostingView<FleetView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

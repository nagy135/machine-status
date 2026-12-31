import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Sits in the bottom right corner above other windows. Takes the keyboard when it opens, while the app you work in
/// stays active and gets the keyboard back when it closes.
final class StatusPanel: NSPanel {
  private static let margin: CGFloat = 16
  private let fleet: Fleet
  private var area = NSRect.zero
  private var contentSize = NSSize(width: FleetView.width, height: 200)
  private let host: ClickThroughHost
  private var isSmall = false
  override var canBecomeKey: Bool { true }

  init(fleet: Fleet) {
    self.fleet = fleet
    host = ClickThroughHost(rootView: FleetView(fleet: fleet))
    super.init(
      contentRect: NSRect(origin: .zero, size: contentSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    title = "Machine Status"
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .floating
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    host.sizingOptions = []
    contentView = host
    setSmall(false)
  }

  private func setSmall(_ isSmall: Bool) {
    self.isSmall = isSmall
    host.rootView = FleetView(
      fleet: fleet, isSmall: isSmall, expand: { [weak self] in self?.setSmall(false) },
      resized: { [weak self] size in
        self?.contentSize = size
        self?.place()
      })
  }

  /// The small panel stays while you work, so the keyboard goes back to the app under it.
  private func shrink() {
    setSmall(true)
    orderOut(nil)
    if NSApp.isActive {
      NSApp.hide(nil)
      NSApp.unhideWithoutActivation()
    }
    orderFrontRegardless()
  }

  func toggle() { if isVisible { hide() } else { show() } }

  func show() {
    let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    area = screen?.visibleFrame ?? .zero
    setSmall(false)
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
    let width = contentSize.width
    let height = min(contentSize.height, area.height - 2 * Self.margin)
    guard height > 0 else { return }
    setFrame(
      NSRect(
        x: area.maxX - width - Self.margin, y: area.minY + Self.margin,
        width: width, height: height), display: true)
    invalidateShadow()
  }

  override func keyDown(with event: NSEvent) {
    let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch (Int(event.keyCode), mods) {
    case (kVK_Escape, []), (kVK_ANSI_Q, []): hide()
    case (kVK_ANSI_M, []): if isSmall { setSmall(false) } else { shrink() }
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

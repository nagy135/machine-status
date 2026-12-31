import AppKit

@MainActor
final class App: NSObject, NSApplicationDelegate {
  private lazy var panel = StatusPanel(fleet: Fleet())

  func applicationDidFinishLaunching(_ notification: Notification) { panel.show() }

  // Opening the app again shows or closes the panel, so any launcher can toggle it.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    panel.toggle()
    return false
  }

  func applicationWillTerminate(_ notification: Notification) { panel.hide() }
}

// A machine that closes its connection must not end the app.
signal(SIGPIPE, SIG_IGN)

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = App()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  withExtendedLifetime(delegate) { app.run() }
}

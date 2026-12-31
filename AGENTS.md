# Machine Status

A macOS app in SwiftUI and AppKit without a Dock icon. See `README.md` for what it does.

## Checks

`swift test` runs all tests. The panel's look, keyboard and mouse have no automated tests. Check them in the running app after changing `FleetView.swift` or `StatusPanel.swift`.

## Deploy

- **Runs on** the Sensory Mac, as the local user `Viktor`, from the checkout `/Users/Viktor/Code/machine-status`. No server is involved.
- **Branch** `master`, pushed directly to `origin` (`github.com/nagy135/machine-status`). There is no relay.
- **Order**: run the tests, commit, push, then run `./scripts/install.sh`. It builds a release, replaces `/Applications/Machine Status.app` and opens it, which shows the panel and takes the keyboard.
- **Verify**: `codesign --verify --strict "/Applications/Machine Status.app"`, the process runs from that path, and its binary is the one just built.
- **Shortcut**: keybind-launcher opens the app by its bundle ID `io.github.nagy135.machine-status`. That binding lives in `nagy135/nix-hosts` under `darwin/home/keybind-launcher.nix`, so keep the ID stable.

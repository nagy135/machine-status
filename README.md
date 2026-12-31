# machine-status

A native macOS panel with the CPU use, memory, storage and temperature of this Mac and every Linux machine and Mac on your [Tailscale](https://tailscale.com) network, as pie charts in the bottom right corner of the screen.

Open the app to show the panel. Press q or esc, or open the app again, to close it. It stays above other windows and updates every 5 seconds. The circle at the top right fills up until then. Click a machine for its load, swap and uptime.

Press m to shrink the panel to a few small pies in the corner, so you can keep it open while you work. In each row they show CPU, memory, storage and temperature. The keyboard goes back to the app you were in. Click the small panel for the full one. The panel always opens in full.

## Install

Requires macOS 14 or newer, Xcode and Tailscale.

```sh
git clone https://github.com/nagy135/machine-status.git
cd machine-status
./scripts/install.sh
```

This puts **Machine Status** in Applications. Run the script again to update.

## Shortcut

The app has no shortcut of its own. Bind this command in a launcher to toggle the panel:

```sh
/usr/bin/open -g -b io.github.nagy135.machine-status
```

The panel takes the keyboard when it opens and hands it back when it closes. If you click another window in between, click the panel before you press q. ⌘Q quits the app.

## Machines

The app connects with SSH while the panel is open. It only reads, installs nothing and leaves nothing running after you close the panel. Between openings it does no work.

SSH has to work without a password. The app never accepts an unknown host key, so connect once in a terminal first. Machines that need another user, address or port go in `~/.config/machine-status/machines.json`, by their Tailscale name:

```json
{
  "server": "admin@server.example.ts.net",
  "homeassistant": "ssh://root@homeassistant.example.ts.net:22222"
}
```

## Reading the pies

- **CPU** is how busy all cores together are. The load in the details also counts work that waits, for example for a slow disk.
- **Temperature** fills the pie at 100 °C. Virtual machines, Intel Macs and Macs you reach over SSH don't report one.
- **Orange with a warning sign** means a CPU that is at least 90% busy with more load than cores for 5 minutes, 90% of the memory or 85% of the storage used, or 85 °C.
- **Faded pies** are from the last time the panel was open. They return to full color when the machine answers.

## Development

```sh
swift test
```

# machine-status

A native macOS panel with the load, memory, storage and temperature of this Mac and every Linux machine and Mac on your [Tailscale](https://tailscale.com) network, as pie charts in the bottom right corner of the screen.

Open the app to show the panel and open it again to close it. It stays above other windows, leaves the keyboard to the app you work in and updates every few seconds. Click a machine for its processor use, swap and uptime.

## Install

Requires macOS 14 or newer, Xcode and Tailscale.

```sh
git clone https://github.com/nagy135/machine-status.git
cd machine-status
./scripts/install.sh
```

This puts **Machine Status** in Applications. Run the script again to update.

## Shortcut

The app has no shortcut of its own. Bind this command in a launcher to toggle the panel without taking focus:

```sh
/usr/bin/open -g -b io.github.nagy135.machine-status
```

After a click in the panel, esc or q closes it and ⌘Q quits the app.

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

- **Load** is the work of the last minute per core. At 100% all cores are busy. Above that the pie is full and work has to wait.
- **Temperature** fills the pie at 100 °C. Virtual machines, Intel Macs and Macs you reach over SSH don't report one.
- **Orange with a warning sign** means more load than cores, now and over 5 minutes, 90% of the memory or 85% of the storage used, or 85 °C.
- **Faded pies** are from the last time the panel was open. They return to full color when the machine answers.

## Development

```sh
swift test
```

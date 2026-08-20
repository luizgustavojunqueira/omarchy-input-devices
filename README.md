# Input Devices

An Omarchy shell (Quickshell) bar widget that lists every input device Hyprland
has bound — keyboards, touchpads, mice, tablets, touchscreens, whether they came
in over USB, Bluetooth, I2C or the laptop's PS/2 port — and puts a switch on
each one.

![The Input Devices panel](preview.png)

The bar button shows a count when anything is switched off.

```
󰌌 1        ← one device disabled
```

## Why it grabs instead of configuring

The obvious mechanism is Hyprland's own `device { enabled = false }`. It is a
trap. Hyprland *destroys* the device, and reloading the config does not bring it
back — only a real hotplug does:

| Device | What it took to undo | 
|--------|----------------------|
| USB mouse | unplug and replug the dongle |
| Laptop touchpad | Fn+F10 |
| PS/2 laptop keyboard | `unbind`/`bind` on `atkbd` as root, or a relogin |

That is a one-way door wearing the costume of a switch, and it is worse than it
sounds: switching off one pointer took the touchpad down with it, leaving no way
to click the switch back on.

So this takes the device away at the kernel instead. A holder process opens the
evdev node and calls `EVIOCGRAB`, which routes that device's events exclusively
to the holder — Hyprland stops seeing them. Kill the holder and the device is
back that instant.

```
state   ~/.local/state/omarchy-input-devices/state.json   what should be off
grabs   ~/.local/state/omarchy-input-devices/grabs/*.pid  what is off right now
```

Nothing is written to any config and nothing is reloaded. Grabbing needs
read/write on `/dev/input/event*`, which the `input` group already has — no root
anywhere. A holder that dies for any reason, `kill -9` included, releases its
grab with its file descriptor, so the failure mode is "the device comes back",
never "the device is stuck off".

### Across a replug

A holder follows its device by id, not by file descriptor. Event numbers are
handed out fresh every time something is plugged in, so a switched-off mouse
that gets unplugged comes back on a *different* node — and a holder pinned to
the old one would sit on a dead descriptor while the device worked away, still
showing "off" in the panel. Instead the holder notices the removal (a gone
evdev node reports `POLLERR` and reads `ENODEV`), re-resolves the id, and
re-grabs whatever node the device returned on.

### Across a reboot

Grabs are processes, so nothing is held after a logout. What happens next is a
setting at the bottom of the panel, **Keep devices switched off after a reboot**,
on by default:

- **on** — the panel runs `sync` at shell start and re-applies what was switched
  off. The guard runs again there, so unplugging your external keyboard and
  logging back in cannot re-grab the built-in one and leave you with nothing.
- **off** — the panel runs `reset` instead, and every session starts clean.

## What this can see

An exclusive grab means exactly what it says: while a device is switched off,
its events go to the holder process and nowhere else. For a keyboard, that is
every keystroke. It is worth being plain about that, because it is the reason
the switch works at all — Hyprland stops seeing the device precisely because
something else is receiving it.

What the holder does with those events is read them and drop them:

```python
try:
    while os.read(fd, 4096):
        pass
except BlockingIOError:
    continue
```

That is the whole of it — `drain_until_gone()` in
[`bin/omarchy-input-devices`](bin/omarchy-input-devices). The bytes are never
decoded into key codes, never buffered, never written anywhere, never sent
anywhere. Reading is not optional: a grabbed device whose events nobody collects
just fills its kernel buffer, and the same read doubles as the unplug detector.

The rest of the surface, so you can check it rather than take my word:

- **A device that is switched on is not opened at all.** No holder exists for it,
  so there is no descriptor and nothing to read. Grabs exist only for devices you
  explicitly switched off, one process each, visible in `ps` and listed in
  `~/.local/state/omarchy-input-devices/grabs/`.
- **No network, ever.** The helper shells out to `hyprctl` and reads
  `/proc/bus/input/devices`. There is no socket anywhere in it.
- **No root, and no new privilege.** Grabbing needs the `input` group, which you
  already have if this works. That membership by itself lets *any* process
  running as you read *every* input device — this plugin does not widen that, it
  just uses it.
- **Kill it and it stops.** `omarchy-input-devices reset`, `pkill -f
  omarchy-input-hold`, or logging out all end every grab immediately.

The honest caveat: like every Omarchy plugin, the QML half runs unsandboxed
inside your long-lived `omarchy-shell` process. That is a property of the plugin
system, not of this plugin, and it is the reason the registry tells you to read
what you install. This one is a little over a thousand lines across three files,
but the part that ever touches your keystrokes is the twenty in
`drain_until_gone` — everything else enumerates devices or draws the panel.

## One kernel device, two roles

The unit of control is the kernel device, not the Hyprland device. A Logitech
gaming mouse publishes a full 297-key bitmap on its own node, so Hyprland binds
it as *both* a keyboard and a pointer — and a grab takes the whole node. Those
rows sit in their own **Keyboard + pointer** group and say plainly that
switching one off switches off both. Pretending the halves were separable would
be a lie the switch could not keep.

Bus type ("USB", "Bluetooth", "Built-in (I2C)") comes from
`/proc/bus/input/devices`, which is world-readable. Devices Hyprland never bound
— audio jacks, the PC speaker — are filtered out entirely. Buttons, lid and
radio switches, WMI hotkeys, and virtual devices go into a **System & virtual**
group that stays folded away until you ask for it (right-click the bar button).

## The guard

Two rules, and both are checked against the state the system would actually be
in afterwards:

- at least one keyboard stays on
- at least one mouse or touchpad stays on

```
$ omarchy-input-devices set pixa3848-00-093a-3848-touchpad off
refusing: this is the only mouse or touchpad left; connect another one
first, or pass --force
```

The panel greys those rows out and spends their subtitle line saying why,
instead of offering a toggle that bounces back. Combo devices are counted under
both rules, so switching off a gaming mouse can trip either one.

Note that none of this reaches the TTY, GRUB, or the LUKS passphrase prompt.
Those read the keyboard well below Hyprland, and a grab held by a process in
your session does not exist there.

## Install

```bash
omarchy plugin add https://github.com/luizgustavojunqueira/omarchy-input-devices.git --enable
```

It touches no Hyprland config. Move it around the bar with:

```bash
omarchy bar move io.github.luizgustavojunqueira.input-devices --section right
```

Right-clicking the bar button toggles the system-and-virtual group.

### Requirements

Your user must be in the `input` group — that is what grants read/write on
`/dev/input/event*`, and it is the only privilege this plugin needs:

```bash
groups | grep -q input || sudo usermod -aG input "$USER"   # then log out and back in
```

## CLI

The helper is usable on its own, and prints JSON:

```bash
bin/omarchy-input-devices list
bin/omarchy-input-devices set at-translated-set-2-keyboard off
bin/omarchy-input-devices set at-translated-set-2-keyboard on
bin/omarchy-input-devices sync    # re-apply state after a login
bin/omarchy-input-devices reset   # release every grab and forget the state
```

`reset` is the panic button, and it works from a TTY.

## Hacking

`omarchy plugin add` clones into `~/.config/omarchy/plugins/<id>/`, and the
validator refuses symlinks anywhere inside a plugin folder — so a working copy
cannot simply be linked in. `./dev-install.sh` clones this repo into place and
enables it; re-run it after editing.

```bash
omarchy plugin validate .    # the same check `plugin add` runs
./dev-install.sh
omarchy-shell shell rescanPlugins
```

If the widget stops responding to IPC after several rescans, restart the shell:
`omarchy restart shell`.

Layout:

```
manifest.json               plugin id, kind, bar widget metadata
Panel.qml                   bar button + popout, all rendering
Model.js                    grouping, naming, icons — pure functions
bin/omarchy-input-devices   enumeration, the guard, and the evdev grabs
preview.png                 marketplace listing image
```

## Uninstall

```bash
omarchy plugin remove io.github.luizgustavojunqueira.input-devices
```

Every grab dies with the session, and no config file was ever touched, so
there is nothing else to undo. To drop the grabs without uninstalling:

```bash
bin/omarchy-input-devices reset
```

## License

MIT — see [LICENSE](LICENSE).

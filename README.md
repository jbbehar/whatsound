# WhatSound

**Ever got a ding and you don't know where it came from? Ain't nobody got
time for that — so I made a thing.**

A macOS menu bar app that answers one question: what just made that noise?

Click the menu bar icon and you get your recent alert sounds in reverse
chronological order — time, app icon, app name. Click an entry and that app
comes forward so you can go deal with whatever wanted your attention.

```
19:17:20   Signal
19:17:11   Messages
19:16:43   Messages
19:11:45   Wallet
19:10:26   Signal
```

Useful if you run a lot of chat and meeting apps at once and they all ding in
roughly the same register.

---

## Before you install: Xcode Command Line Tools

**This is the only prerequisite.** WhatSound compiles on your own Mac rather
than shipping as a ready-made app (see [why](#why-it-builds-from-source)
below), so it needs Apple's Swift compiler. That compiler ships in a free
Apple package called the Xcode Command Line Tools.

You do **not** need full Xcode — that's a 15 GB download. The Command Line
Tools are about 1 GB.

> **You can skip this whole section if you like.** `install.sh` checks for
> the tools, and if they're missing it offers to install them for you,
> triggers Apple's own installer, and waits for it to finish before carrying
> on. Just run `./install.sh` and answer the prompt. The rest of this section
> is for anyone who'd rather do it by hand or hits a snag.

### Check whether you already have them

```bash
xcode-select -p
```

If that prints a path — usually `/Library/Developer/CommandLineTools`, or
`/Applications/Xcode.app/Contents/Developer` if you have full Xcode — you're
set. Skip ahead to [Install](#install).

If it prints `xcode-select: error: unable to get active developer directory`,
you need to install them.

### Install them

```bash
xcode-select --install
```

A system dialog appears. Click **Install**, accept the licence, and wait —
typically five to fifteen minutes depending on your connection. No Apple ID
or developer account is required; it's a free Apple package and the dialog
comes from macOS itself.

When it finishes, confirm with:

```bash
swiftc --version
```

You should see something like `Apple Swift version 6.x`. Now you're ready.

### If something goes wrong

- **"Can't install the software because it is not currently available from
  the Software Update Server"** — this usually means the tools are partially
  installed. Remove and retry:
  ```bash
  sudo rm -rf /Library/Developer/CommandLineTools
  xcode-select --install
  ```
- **You have full Xcode but `swiftc` isn't found** — point the toolchain at
  it:
  ```bash
  sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
  ```
- **The installer runs but the build still fails** — you may need to accept
  the licence once:
  ```bash
  sudo xcodebuild -license accept
  ```

`install.sh` verifies the compiler can actually build something before it
touches anything — not just that `swiftc` exists, since an unaccepted licence
leaves a compiler that's present but non-functional. If anything's wrong it
stops with the relevant fix above, and it will never leave you
half-installed.

---

## Install

```bash
git clone https://github.com/jbbehar/whatsound.git
cd whatsound
./install.sh
```

About twenty seconds. It builds the app, generates the icon, installs to
`~/Applications`, and sets it to start at login.

To remove everything it created:

```bash
./install.sh --uninstall
```

That deletes the app, the login item, and the CLI. Nothing else is touched.

### Requirements

- macOS 13 (Ventura) or later
- Xcode Command Line Tools — see [above](#before-you-install-xcode-command-line-tools)

No Homebrew, no Python, no package manager, no dependencies, no network
access during the build.

---

## Why it builds from source

A prebuilt `.app` passed between Macs gets quarantined by Gatekeeper and
refused, because it isn't signed with a paid Apple Developer ID
($99/year) and notarized by Apple. Recent macOS versions removed the
convenient right-click-to-open escape hatch, so you'd be digging through
System Settings → Privacy & Security every time.

Compiling on the machine that runs it sidesteps all of that. The binary is
built locally and signed locally, so macOS treats it as yours and runs it
without argument. The tradeoff is needing the Command Line Tools, which is a
smaller ask than walking someone through Gatekeeper.

## How it works

macOS's notification daemon, `usernoted`, logs every notification it presents
along with the originating app's bundle identifier and the presentation
options it used. When a sound is played, the options list literally contains
`"sound"` — which is how WhatSound tells an audible alert apart from a silent
banner.

The app tails `log stream` for those events and keeps the last 60 in memory.
On launch it backfills the previous two hours from `log show`, so the list
isn't empty the first time you open it.

**No audio is captured or recorded.** Nothing is written to disk, and nothing
leaves your machine. It reads the same system log you could read yourself
with the `log` command in Terminal.

## What it won't catch

Sounds that bypass the notification system — a Teams call ringtone, Discord's
join and leave blips, UI click feedback — are played directly to CoreAudio by
the app and never touch `usernoted`. Those won't appear in the list.

The bundled CLI has a `-v` flag that shows short CoreAudio bursts alongside
the notification list, which is usually enough to infer what a mystery in-app
sound was:

```bash
whatsound 10m -v
```

## The CLI

`install.sh` also drops a standalone `whatsound` script into `~/.local/bin`:

```bash
whatsound          # last 10 minutes
whatsound 2m       # you just heard something
whatsound 3h       # what have I been interrupted by all afternoon
whatsound 2m -v    # include non-notification audio
```

Handy over SSH, or if you'd rather not run a menu bar app at all. macOS keeps
roughly 30 hours of unified logs, so it works retrospectively with nothing
running in the background.

## Adding app names

Apps show a friendly name where one is known and their raw bundle ID
otherwise — though most unknown apps resolve automatically through
LaunchServices. To hard-code one, add a line to the `table` dictionary in
`friendlyName()` in `main.swift` and re-run `./install.sh`.

## Files

| File | Purpose |
|---|---|
| `install.sh` | Builds and installs everything; `--uninstall` removes it |
| `main.swift` | The menu bar app |
| `makeicon.swift` | Draws the app icon at all ten required sizes |
| `whatsound` | Standalone command-line version |

The icon is drawn in code rather than shipped as a bitmap, so it regenerates
sharp at every size on any display.

## Licence and disclaimer

MIT — see [LICENSE](LICENSE). Copyright © 2026 Relentless Solutions.

Provided **"as is", without any recourse or liability. Use at your own
risk.** This is a personal utility shared in case it's useful to someone
else, not a supported product. It reads a system log and draws a menu; it
should be harmless, but no warranty of any kind is offered or implied.

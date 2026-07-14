<div align="center">

<img src="icon/AppIcon.svg" width="128" alt="CaffeineTimer app icon">

# CaffeineTimer

**A tiny macOS menu-bar app that keeps your Mac awake for a set duration.**

Like the `caffeinate` command-line tool — but with a coffee-cup in your menu bar, pick-a-duration menu, a live countdown, and a notification when time's up.

![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6-orange)
![Arch](https://img.shields.io/badge/arch-Apple%20Silicon-lightgrey)
![Menu bar app](https://img.shields.io/badge/UI-menu%20bar%20only-success)
![License](https://img.shields.io/badge/license-MIT-green)

</div>

---

## Overview

CaffeineTimer lives entirely in your menu bar (no Dock icon, no window). Click the
coffee-cup icon, choose how long you want your Mac to stay awake, and it prevents the
display and system from going to sleep for exactly that long — then quietly releases the
hold and lets your Mac sleep normally again.

It uses the **same underlying mechanism as Apple's built-in `caffeinate` tool** (an IOKit
power assertion), so there's no background daemon, no helper process, and no third-party
dependencies — just one small native app.

## Screenshots

<div align="center">

<img src="docs/menu.jpg" width="410" alt="CaffeineTimer menu bar dropdown with a timer running: red cup and countdown, live progress bar, preset durations, Custom, and Stop">
&nbsp;
<img src="docs/settings.jpg" width="410" alt="CaffeineTimer Settings window: launch at login, allow display to sleep, battery and Low Power Mode guards, and a timer-end animation picker">

<sub>The menu-bar dropdown with a timer running · the Settings window</sub>

</div>

## Features

- ☕️ **Menu-bar only** — outline cup when idle; tinted red cup with a compact countdown
  when a timer is running.
- ⏱ **Preset durations** — **15 / 30 / 60 / 120 minutes** and **Indefinite**.
- 🎚 **Custom duration** — pick **Custom…**, or just **hold ⌥ Option and drag straight
  from the cup icon** to stretch a duration across the screen (⌥ = seconds, ⇧ = hours).
- 🔁 **Single active timer** — picking a new duration *replaces* the running one
  (releases the old keep-awake, starts the new, resets the countdown). No stacking.
- 👀 **Live time remaining** — open the menu while a timer runs to see exactly how much
  time is left; a steady monospaced countdown in the menu bar.
- ✋ **Stop early** — a **Stop** item ends the keep-awake before it expires.
- 🔋 **Battery-smart** — optional guards in Settings auto-stop the keep-awake below a
  battery threshold or when **Low Power Mode** turns on.
- 🚀 **Launch at login** — one toggle (SMAppService); no login-item scripting.
- 🎉 **Timer-end flourish** — an optional celebration when a timer ends (ripple, screen-edge
  glow, confetti, or coffee steam — off by default, with a Preview).
- 🔔 **Notifications** — a confirmation when you start a timer and another when it expires
  naturally (with a graceful fallback if notifications are denied).
- ⬆️ **Check for Updates** — a lightweight built-in check against GitHub Releases (no Sparkle).
- 🪶 **Featherweight & native** — AppKit + IOKit + UserNotifications only. No subprocess,
  no dependencies, no telemetry.

## How to use

1. Click the **coffee-cup icon** in the menu bar.
2. Choose a duration — **15 / 30 / 60 / 120 min** or **Indefinite**.
3. The cup turns red and shows a countdown; a notification confirms the timer started.
4. To check the time left, just open the menu again.
5. To end it early, open the menu and choose **Stop**. (Choosing a different duration also
   replaces the current timer.)
6. When the timer expires on its own, the keep-awake is released and you get a
   notification.

> **Notifications off?** If you've denied notification permission, the menu shows a
> **"Turn On Notifications…"** shortcut that jumps to the right pane in System Settings.
> The red menu-bar cup is always the primary visual confirmation regardless.

## Installation

> Requires **macOS 13 (Ventura) or later** on **Apple Silicon**.

### Download the DMG

1. Download the latest **`CaffeineTimer-x.y.z.dmg`** from the
   [Releases page](https://github.com/marcvig/caffeine-timer/releases/latest).
2. Open it, then drag **CaffeineTimer** into your **Applications** folder.
3. Launch it — the coffee-cup appears in your menu bar.

The app is signed with a Developer ID and **notarized by Apple**, so it opens without an
"unidentified developer" warning.

### Homebrew

Install from the personal tap. Homebrew 6+ requires you to **trust** a third-party tap once
before installing:

```sh
brew tap marcvig/tap
brew trust --cask marcvig/tap/caffeine-timer   # one-time, required by Homebrew 6+
brew install --cask marcvig/tap/caffeine-timer
```

Update later with `brew upgrade --cask caffeine-timer`.

### Build from source

> Requires the Xcode **Command Line Tools** (no full Xcode needed).

```sh
git clone https://github.com/marcvig/caffeine-timer.git
cd caffeine-timer
./build.sh                      # builds, bundles, signs → dist/CaffeineTimer.app
open dist/CaffeineTimer.app     # launch it
```

`build.sh` also installs the app to `/Applications` (or `~/Applications` if that isn't
writable; override with `INSTALL_DIR=...`).

## How it works (architecture)

| Concern | Implementation |
|---|---|
| **Keep-awake** | IOKit power assertion (`IOPMAssertionCreateWithName` with `kIOPMAssertionTypePreventUserIdleDisplaySleep`) — the same approach as the `caffeinate` CLI. The assertion is released on stop, expiry, replacement, and app quit. No subprocess. |
| **UI** | AppKit `NSStatusItem` + `NSMenu`, configured as an `LSUIElement` / `.accessory` agent app (no Dock icon). |
| **Countdown** | A repeating `Timer` on the common run-loop mode updates the status-item title; `NSMenuDelegate.menuWillOpen` refreshes the menu text right before it's shown. |
| **Notifications** | `UserNotifications` (`UNUserNotificationCenter`) with on-demand authorization and a system-beep fallback when denied. |

State is modeled as a small state machine — `idle`, `timed(end, totalSeconds)`, or
`indefinite` — which guarantees only one keep-awake is ever active at a time.

## Project layout

```
.
├── Package.swift                 # SwiftPM executable target (AppKit + UserNotifications + IOKit)
├── Sources/CaffeineTimer/
│   ├── main.swift                # app bootstrap (.accessory activation policy)
│   ├── AppDelegate.swift         # lifecycle wiring
│   ├── MenuBarController.swift   # status item, menu, timer state machine, countdown
│   ├── CaffeineController.swift  # IOKit power-assertion wrapper (start/stop)
│   └── NotificationManager.swift # UNUserNotificationCenter wrapper + fallbacks
├── build.sh                      # build + bundle + codesign + install
├── make_dmg.sh                   # build a polished drag-to-Applications DMG
├── make_icns.sh                  # render app icon (.icns) + menu glyph (.pdf) from SVG
└── icon/                         # AppIcon.svg, MenuIcon.svg, and generated assets
```

## Building & development

> **Environment:** macOS, Swift 6 (developed on 6.3), Apple Silicon, Command Line Tools
> only — no `.xcodeproj`. The build path is SwiftPM plus a hand-assembled `.app` bundle.

```sh
./build.sh                 # build + bundle + sign → dist/CaffeineTimer.app, install
./build.sh --notarize      # also zip, submit to Apple's notary service, and staple
./make_dmg.sh              # build the signed/notarized DMG (run after --notarize)
./make_icns.sh            # regenerate icons after editing icon/*.svg
```

Verify the keep-awake is actually holding while a timer runs:

```sh
pmset -g assertions        # look for PreventUserIdleDisplaySleep owned by CaffeineTimer
```

Code signing uses a Developer ID identity if one is present in the keychain (override with
`CODESIGN_IDENTITY=...`), otherwise it falls back to ad-hoc signing.

## Requirements

- **To run:** macOS 13 (Ventura) or later. Apple Silicon. *(Developed and tested on
  current macOS.)*
- **To build:** Xcode Command Line Tools with a Swift 6 toolchain.

## Notes & gotchas

- **Notifications need a real signed `.app`.** Running the bare binary traps
  `UNUserNotificationCenter.current()`, and notification authorization only persists
  reliably when the app is signed with a stable identity.
- **Focus modes suppress banners.** A "Do Not Disturb" / "Reduce Interruptions" Focus will
  silently hold back the banner (the notification still lands in Notification Center).
- **Indefinite mode** keeps your Mac awake until you explicitly Stop it or quit the app.

## License

Released under the [MIT License](LICENSE) — © 2026 Marc Vigod. Use it, modify it, ship it;
provided as-is, with no warranty.

---

<div align="center">
Made with ☕️ for staying awake, by Marc Vigod.
</div>

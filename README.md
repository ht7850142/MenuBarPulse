<div align="center">

<img src="docs/assets/icon.png" width="112" height="112" alt="MenuBarPulse Icon" />

# MenuBarPulse

**Ultra-lightweight native macOS menu bar system monitor & zero-permission icon collapser**

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white)](https://github.com/ht7850142/MenuBarPulse/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](Package.swift)
[![AppKit](https://img.shields.io/badge/UI-Pure%20AppKit-0A84FF)](Sources/MenuBarPulse)
[![Bundle Size](https://img.shields.io/badge/Bundle-~808%20KB-34C759)](https://github.com/ht7850142/MenuBarPulse/releases)
[![Permissions](https://img.shields.io/badge/Permissions-Zero-30D158)](#zero-permission-architecture)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**English** · [简体中文](README_ZH.md)

[Screenshots](#screenshots) · [Features](#features) · [Installation](#installation) · [Usage](#usage--shortcuts) · [Architecture](#zero-permission-architecture) · [Translations](#multi-language--contributing-translations) · [Changelog](CHANGELOG.md)

</div>

---

## Why MenuBarPulse?

Most macOS menu bar tools force a trade-off: heavy monitoring suites consume significant memory and horizontal space on notched MacBooks, while icon managers often require Accessibility / Screen Recording permissions and break across macOS updates.

**MenuBarPulse** combines **always-visible ultra-compact system monitoring (`169pt` default)** with **on-demand zero-permission icon collapsing** in one pure **Swift + AppKit** binary — no Electron, no SwiftUI runtime overhead, no third-party dependencies, and **0 memory leaks**.

---

## Screenshots

### Frosted-Glass Dashboard (`NSPopover`) — Overview & Native `NSSwitch` Settings (Light / Dark)

<p align="center">
  <img src="docs/assets/dashboard-en.png" width="100%" alt="MenuBarPulse Dashboard English (Light and Dark)" />
</p>

### Ultra-Compact Menu Bar Styles (`169pt` default)

<p align="center">
  <img src="docs/assets/menubar-showcase.png" width="460" alt="MenuBarPulse Menu Bar Showcase" />
</p>

> *Shown above: default single-bar light (`169pt`), dark discharging (`-5.2W`), high-load color alert (`15%`), charging (`+38W`), optional GPU module (`200pt`), and English `Hold` / `Full` battery limit indicators.*

---

## At a Glance

Measured on Apple M5 (`macOS 27.2`, Release build `v1.2.0`):

| Metric | Value |
| :--- | :--- |
| **App Bundle Size** | `808 KB` (executable `480 KB` + icon `273 KB` + 4 `.lproj` bundles) |
| **Release Archive (`.zip`)** | `~486 KB` |
| **Idle Memory (`footprint`)** | `~15 MB` (peak `16 MB`) |
| **Idle CPU Usage** | `0.0% – 0.7%` (pauses to `0%` on sleep / lock / display off) |
| **Memory Leaks (`leaks`)** | `0 leaks for 0 total leaked bytes` |
| **Default Menu Bar Width** | `169.0 pt` (Network + CPU & Temp + Memory + Battery & Watts) |
| **Permissions Required** | **None** (zero Accessibility, Screen Recording, or network access) |
| **Third-Party Dependencies** | **Zero** |

---

## Features

### 1. Compact Menu Bar Monitor (Always Visible)
- **Network Speed** — Real-time `↑ / ↓` throughput with `< 512 B/s` idle noise floor (prevents pointless redraws). Filter to **primary default-route interface** (with graceful fallback when routed through VPN `utun*`) or **all physical interfaces**.
- **CPU & Die Temperature** — Total CPU load + Apple Silicon thermal reading (capped at 6 evenly spaced sensors, throttled every 4s).
- **Memory** — Activity Monitor formula (`App + Wired + Compressed`) with **vertical pill bar + `%` + `GB`** (4 display styles available).
- **Battery & Live SMC Wattage** — Inner percentage inside a crisp battery silhouette + charging bolt + **2s real-time `AppleSMC` wattage** (`Hold` on macOS 80% charge limit / `Full` when charged / `-W` discharging / `+W` charging).
- **Optional Modules** — Toggle **Disk I/O** (`R / W`) and **GPU Utilization** (`IOAccelerator`), both off by default to preserve the `169pt` width.
- **3 Layout Modes** — **Single Bar** (minimal spacing), **Dual Block** (Core + Battery), or **Split Modules** (each `⌘`-draggable).

### 2. Zero-Permission Icon Collapser (On Demand)
- Uses a dynamic spacer `NSStatusItem` — no private window APIs, no Screen Recording, no Accessibility prompts.
- Hold `⌘` and drag any third-party menu bar icon to the left of the `|` divider to hide/show it.
- Supports **click toggle**, **hover to expand**, **auto-collapse timer** (`5s / 10s / 30s`), and **global hotkey (`⌃⌥H`)**.
- When disabled, the collapse items are completely removed from the menu bar (zero system overhead).

### 3. Frosted-Glass Dashboard (`NSPopover`)
- **Overview Tab**:
  - **60-sample CoreGraphics sparklines** for CPU, GPU, Memory, and dual-series Network with **interactive hover scrubbing** (hairline cursor + value & relative time pill).
  - **Per-core CPU bars** with hover tooltip (`Core N: X%`) and chip topology subtitle (e.g., `Apple M5 · 10 cores (4P+6E)`).
  - **Segmented Memory Bar** (App / Wired / Compressed), **Swap usage**, and **Memory Pressure badge** (`Normal` / `Warn` / `High`).
  - **Primary NIC & Click-to-Copy LAN IPv4**, plus Disk I/O rates and session totals.
  - **Battery Health %**, live whole-machine power (`PSTR`), adapter wattage, cycle count, and time remaining.
  - **Top 3 Processes** (lazy-loaded with 15s cache, in-place resample button, click to focus app). Multi-process apps (e.g., WeChat, Electron browsers) are **deduplicated via `/usr/bin/footprint`** so shared memory is never double-counted.
- **Settings Tab**:
  - Modern macOS native **`NSSwitch`** toggles that update live **without closing the popover**.
  - Instant in-app **Language** selector, layout/style pickers, unit toggles, refresh interval, collapse options, and Launch at Login (`SMAppService`).

### 4. Built-in Efficiency & Multi-Language
- **On-Demand Polling** — Disabled modules are never polled; GPU, Swap, Memory Pressure, `PSTR` system watts, and LAN IP are only queried when visible or when the dashboard/menu is open.
- **Smart Sleep & Low Power** — Stops sampling automatically on system sleep, display sleep, screen lock, and user switch; automatically doubles refresh interval when macOS Low Power Mode is enabled.
- **4 Languages + Optical CJK Sizing** — Ships with **English**, **简体中文**, **繁體中文**, and **日本語**, with refined optical font scaling tailored specifically for CJK characters.

---

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Apple Silicon** recommended (for die temperature, `AppleSMC` live wattage, and `IOAccelerator` GPU stats)
- **Xcode 16+** (only if building from source)

---

## Installation

### Option 1: Download Prebuilt Release (Fastest)

1. Download `MenuBarPulse-1.2.0-macos.zip` from [**GitHub Releases**](https://github.com/ht7850142/MenuBarPulse/releases).
2. Unzip and drag `MenuBarPulse.app` into `/Applications/`.
3. Because open-source builds are ad-hoc signed (without a paid Apple Developer ID notarization), remove the quarantine flag once before first launch:

```zsh
xattr -cr /Applications/MenuBarPulse.app
open /Applications/MenuBarPulse.app
```

### Option 2: Build & Install from Source

```zsh
git clone https://github.com/ht7850142/MenuBarPulse.git
cd MenuBarPulse
./scripts/install.sh
```

`install.sh` compiles a stripped Release bundle (`-Osize -disable-reflection-metadata -dead_strip`), backs up any previous version to `Backups/MenuBarPulse.previous.zip`, swaps atomically into `/Applications/MenuBarPulse.app` with automatic rollback on launch failure, and cleans up `dist/MenuBarPulse.app` so Spotlight shows a single app.

To build a versioned release archive with SHA-256 checksum:

```zsh
./scripts/package_release.sh
```

> **Note on Mac App Store**: Because MenuBarPulse reads live `AppleSMC` power, `IOHID` thermal sensors, and deduplicated cross-process `footprint`, it is distributed directly via GitHub rather than the sandboxed Mac App Store.

---

## Usage & Shortcuts

| Action | Result |
| :--- | :--- |
| **Left-click** any monitor item | Toggle frosted-glass Dashboard (`Overview` / `Settings`) |
| **Right-click** (or `⌃`-click) | Open native quick context menu |
| **Hold `⌘` + drag** | Rearrange monitors or drag third-party icons left of `\|` to collapse |
| **Click `‹ / ›` button** (or press `⌃⌥H`) | Expand / collapse hidden menu bar icons |
| **Hover over sparklines / core bars** | Scrub exact historical value + seconds ago / single-core load |
| **Click LAN IPv4 address** | Copy local IP address to clipboard |
| **Click a Top Process row** | Focus that app (or open Activity Monitor for background daemons) |

---

## Zero-Permission Architecture

| Metric | macOS Native API | Polling Cadence |
| :--- | :--- | :--- |
| **CPU Load (Total & Per-Core)** | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` | `1 / 2 / 3s` (configurable) |
| **CPU Die Temperature** | `IOHIDEventSystemClient` (max 6 die sensors) | `≥ 4s` throttled |
| **GPU Utilization & VRAM** | `IOAccelerator` `PerformanceStatistics` | Only when GPU module or UI is open |
| **Memory & Swap / Pressure** | `host_statistics64`, `vm.swapusage`, `kern.memorystatus_vm_pressure_level` | RAM every tick; Swap/Pressure on UI open |
| **Network Speed & Primary NIC** | `sysctl(NET_RT_IFLIST2)`, `SCDynamicStore`, `getifaddrs` | `1 / 2 / 3s`; IP on UI open |
| **Disk I/O** | `IOBlockStorageDriver` `Statistics` | Only when Disk module or UI is open |
| **Battery, Health & Power** | `AppleSmartBattery` + `AppleSMC` (`B0AV`, `B0AC`, `PSTR`) | `≥ 2s`; Health/Cycles `≥ 30s`; `PSTR` on UI open |
| **Deduplicated Top 3 Memory** | `proc_pid_rusage` + `/usr/bin/footprint` (concurrent prewarm) | Lazy on open (15s TTL) |
| **Global Hotkey (`⌃⌥H`)** | Carbon `RegisterEventHotKey` | Zero polling |
| **Launch at Login** | `SMAppService.mainApp` | Event-driven |

---

## Multi-Language & Contributing Translations

UI strings are stored in standard macOS `.lproj/Localizable.strings` bundles under `Resources/`:

| Language | File |
| :--- | :--- |
| English (source) | `Resources/en.lproj/Localizable.strings` |
| 简体中文 | `Resources/zh-Hans.lproj/Localizable.strings` |
| 繁體中文 | `Resources/zh-Hant.lproj/Localizable.strings` |
| 日本語 | `Resources/ja.lproj/Localizable.strings` |

To add or improve a translation:
1. Copy `Resources/en.lproj/Localizable.strings` to `Resources/<code>.lproj/Localizable.strings`.
2. Translate values while preserving all keys and format specifiers (`%d`, `%@`, `%.1f`).
3. Validate with `plutil -lint Resources/*.lproj/Localizable.strings` and `xcrun swift test` (includes automated key-parity tests across all locales).

---

## Development & Verification

```zsh
# Validate Info.plist and all localization files
plutil -lint Resources/Info.plist Resources/*.lproj/Localizable.strings

# Run all 23 Swift Testing unit tests
xcrun swift test

# Test atomic installer rollback logic
xcrun swift "$PWD/scripts/install_app.swift" --self-test

# Probe live hardware sensors & process ranking
/Applications/MenuBarPulse.app/Contents/MacOS/MenuBarPulse --probe

# Debug-only headless Retina UI snapshots
xcrun swift build
.build/debug/MenuBarPulse --render-png /tmp/menubar.png
.build/debug/MenuBarPulse --render-popover-png /tmp/popover-en.png --lang en
.build/debug/MenuBarPulse --render-popover-png /tmp/popover-zh.png --lang zh-Hans
```

---

## License

Released under the [MIT License](LICENSE). Copyright © 2026 [ht7850142](https://github.com/ht7850142).

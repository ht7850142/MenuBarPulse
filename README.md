<div align="center">

<img src="docs/assets/icon.png" width="112" height="112" alt="MenuBarPulse Icon" />

# MenuBarPulse

**Ultra-lightweight native macOS menu bar system monitor & zero-permission icon collapser**

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white)](https://github.com/ht7850142/MenuBarPulse/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](Package.swift)
[![AppKit](https://img.shields.io/badge/UI-Pure%20AppKit-0A84FF)](Sources/MenuBarPulse)
[![CI](https://github.com/ht7850142/MenuBarPulse/actions/workflows/ci.yml/badge.svg)](https://github.com/ht7850142/MenuBarPulse/actions/workflows/ci.yml)
[![Bundle Size](https://img.shields.io/badge/Bundle-~860%20KB-34C759)](https://github.com/ht7850142/MenuBarPulse/releases)
[![Permissions](https://img.shields.io/badge/Permissions-Zero-30D158)](#zero-permission-architecture)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**English** · [简体中文](README_ZH.md)

[Screenshots](#screenshots) · [Features](#features) · [Installation](#installation) · [Usage](#usage--shortcuts) · [Architecture](#zero-permission-architecture) · [Translations](#multi-language--contributing-translations) · [Changelog](CHANGELOG.md)

</div>

---

## Why MenuBarPulse?

Most macOS menu bar tools force a trade-off: heavy monitoring suites consume significant memory and horizontal space on notched MacBooks, while icon managers often require Accessibility / Screen Recording permissions and break across macOS updates.

**MenuBarPulse** combines **always-visible ultra-compact system monitoring (`222pt` default with 3-in-1 Memory & Pressure; compact `196pt` option available)** with **on-demand zero-permission icon collapsing** in one pure **Swift + AppKit** binary — no Electron, no SwiftUI runtime overhead, and no third-party dependencies.

---

## Screenshots

### Frosted-Glass Dashboard (`NSPopover`) — Overview & Native `NSSwitch` Settings (Light / Dark)

<p align="center">
  <img src="docs/assets/dashboard-en.png" width="100%" alt="MenuBarPulse Dashboard English (Light and Dark)" />
</p>

### Ultra-Compact Menu Bar & High-Load Color Alerts (`222pt` default / `196pt` compact option)

<p align="center">
  <img src="docs/assets/menubar-showcase.png" width="540" alt="MenuBarPulse Menu Bar Showcase" />
</p>

---

## At a Glance

Measured on Apple M5 (`macOS 27.3.1`, Release build `v1.4.0`):

| Metric | Value |
| :--- | :--- |
| **App Bundle Size** | `860 KB` (executable `534 KB` + icon `268 KB` + 4 `.lproj` bundles) |
| **Release Archive (`.zip`)** | `~514 KB` |
| **Idle Memory (`footprint`)** | `~10–14 MB` (menu bar only); plateaus at `~23–40 MB` after opening the frosted-glass Dashboard + Settings* |
| **App-Owned Swift Objects** | **`< 0.1 MB`** (`0 MB` long-run growth over hours; popover views release 30s after close) |
| **Idle CPU Usage** | `0.0% – 0.4%` (pauses to `0%` on sleep / lock / display off) |
| **Memory Leaks (`leaks`)** | `0 leaks for 0 total leaked bytes` |
| **Default Menu Bar Width** | `222.0 pt` (Network + `CPU` + `CPU T` + 3-in-1 Memory & Pressure + Battery & Watts; compact `196.0 pt` style available) |
| **Permissions Required** | **None** (zero Accessibility, Screen Recording, or network access) |
| **Third-Party Dependencies** | **Zero** |

> *The step from `~10–14 MB` to `~23–40 MB` happens once when macOS loads native `NSSwitch` / `NSSegmentedControl` / CoreUI / Metal / CoreSVG system caches and malloc regions for the popover. Repeated open/close cycles and multi-hour uptime stay flat on that plateau with `0` leaks.

### How It Compares

| Tool | Bundle Size | Typical Memory* | Permissions | Monitor + Collapser | 3rd-Party Deps | License |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **MenuBarPulse** | **`860 KB`** | **`~10–14 MB`** idle (`~23–40 MB` post-dashboard) | **Zero** | **Yes (2-in-1)** | **Zero** | MIT |
| Stats | Larger suite | Higher (multi-module) | None / optional | Monitor only | Yes | MIT |
| iStat Menus | Larger suite | Higher (helper daemon) | Optional / helper | Monitor only | Commercial | Proprietary |
| Hidden Bar | Lightweight | Low | Zero | Collapser only | Minimal | MIT |
| Ice | Moderate | Moderate | Screen Recording (macOS 15+) | Collapser only | Yes | GPL-3.0 |

> *Qualitative reference comparison based on typical default configurations; exact footprint varies by enabled modules and macOS version.

---

## Features

### 1. Compact Menu Bar Monitor (Always Visible)
- **Per-Module Customization** — Every major metric has its own display style in Settings:
  - **Network**: `↑ / ↓` or compact `Down`-only (with `< 512 B/s` idle noise floor and primary-interface / all-physical scope).
  - **Disk I/O**: `R / W` or compact `Total` combined speed.
  - **CPU**: `Label + %`, vertical `Bar + %`, or `User / Sys` split (`U` / `S`).
  - **GPU**: `Label + %` or vertical `Bar + %`.
  - **Memory**: 8 styles (default 3-in-1 `Bar + Usage + Pressure`).
  - **Battery & AC Idle**: 3 battery layouts plus configurable **AC Idle** readout (`System Power (PSTR)`, `Adapter Input (PDTR)`, or `Status Text (Hold/Full)`).
- **Zero-Permission Anti-Hide Mode** — Choose `Off`, `Auto` (automatically pops up a draggable frosted-glass floating pill above windows if long app menus or the notch clip any status item, hiding again when space frees up), or `Float` (always-on-top draggable pill with status bar items removed). Double-click the pill to reset its position.
- **Network Speed** — Real-time `↑ / ↓` throughput with `< 512 B/s` idle noise floor (prevents pointless redraws). Filter to **primary default-route interface** (with graceful fallback when routed through VPN `utun*`) or **all physical interfaces**.
- **CPU Usage (`CPU`) & Independent CPU Temp (`CPU T`)** — Clean two-line `CPU` tile matching `GPU`, paired with a separate toggleable `CPU T` tile reading dynamic **`AppleSMC` core die sensors** (`Te*` E-cores + `Tp*`/`Tc*` P-cores, up to 10 active sensors, matching `macmon` within `< 1°C` — avoids the `IOHID PMU2` 10–15°C under-reading and skips `IOHIDEventSystemClient` on Apple Silicon; throttled every 4s).
- **Memory & Pressure** — Activity Monitor formula (`App + Wired + Compressed`) merged with macOS kernel pressure (`100 - kern.memorystatus_level`, shown as `PR / XX%`) in one default **Bar + Usage + Pressure** tile (8 display styles available, including compact `Bar + Pressure % + Size`, `Bar + Usage % + Pressure %`, and `Bar + Percent + Size`).
- **Battery & Live SMC Wattage** — Inner percentage inside a crisp battery silhouette + charging bolt + **2s real-time `AppleSMC` wattage** (`-W` discharging / `+W` charging; when plugged into AC and paused/full such as macOS 80% charge limit, shows live whole-system power **`PSTR`** matching `macmon`'s `Total`, falling back to `PDTR` or `Hold` / `Full` if unavailable).
- **Optional Modules (5×2 Settings Grid)** — Toggle **Disk I/O** (`R / W`), **GPU Usage** (`GPU`), **GPU Temp** (`GPU T`), **SSD Temp** (`SSD`), and **Battery Temp** (`BAT T`), all off by default.
- **High-Load Color Alerts (Normal = Clean Monochrome)** — Stays crisp monochrome during normal use and tints metric text/bars automatically when load rises:

| Metric | Normal (Mono) | Amber (Yellow) | Orange | Red |
| :--- | :--- | :--- | :--- | :--- |
| **CPU Usage** | `< 60%` | `60% – 74%` | `75% – 89%` | `≥ 90%` |
| **GPU Usage** | `< 50%` | `50% – 74%` | `75% – 89%` | `≥ 90%` |
| **macOS Memory Pressure** | Normal | Warning | — | Critical |
| **Battery (Discharging)** | `> 30%` | `21% – 30%` | `11% – 20%` | `≤ 10%` |
| **CPU Temp** | `< 65°C` | `65 – < 80°C` | — | `≥ 80°C` |
| **GPU Temp** | `< 65°C` | `65 – 74°C` | `75 – 89°C` | `≥ 90°C` |
| **SSD Temp** | `< 60°C` | `60 – < 70°C` | — | `≥ 70°C` |
| **Battery Temp** | `< 35°C` | `35 – 37°C` | `38 – 44°C` | `≥ 45°C` |

> Memory alerts use macOS pressure. The percentage, capacity, and optional pressure percentage (`100 - kern.memorystatus_level`, matching `memory_pressure -Q`) remain visible, and the badge shows “—” when pressure is unavailable. Temperature checks use unrounded Celsius readings. The 60°C and 70°C SSD alerts are app defaults for HID or SMC readings. Controller thresholds vary by drive.
>
> *Active charging highlights the battery icon and watts in green; `Monochrome` mode is always available in Settings.*
- **3 Layout Modes** — **Single Bar** (minimal spacing), **Dual Block** (Core + Battery), or **Split Modules** (each `⌘`-draggable).

### 2. Zero-Permission Icon Collapser (On Demand)
- Uses a dynamic spacer `NSStatusItem` — no private window APIs, no Screen Recording, no Accessibility prompts.
- Hold `⌘` and drag any third-party menu bar icon to the left of the `|` divider to hide/show it.
- Supports **click toggle**, **hover to expand**, **auto-collapse timer** (`5s / 10s / 30s`), and **global hotkey (`⌃⌥H`)**.
- When disabled, the collapse items are completely removed from the menu bar (zero system overhead).

### 3. Frosted-Glass Dashboard (`NSPopover`)
- **Overview Tab**:
  - **60-sample CoreGraphics sparklines** for CPU, GPU, memory, and network traffic. Hover to see each value and its age based on the actual sample time, including after a refresh interval change or a screen lock.
  - **Per-core CPU bars** with hover tooltip (`Core N: X%`), chip topology subtitle (e.g., `Apple M5 · 10 cores (4P+6E)`), **CPU peak & E/P cluster temps**, **fan RPM** (when present), thermal-throttle indicator, and **Load Average (`1m / 5m / 15m`)**.
  - **GPU stages & VRAM** — Render and Tiler utilization alongside `In-Use / Alloc` unified graphics memory.
  - **Segmented Memory Bar** (App / Wired / Compressed), **Swap usage**, **file cache & kernel free margin**, and **Memory Pressure badge** (e.g., `Normal 18%` / `Warn` / `High`, matching `100 - kern.memorystatus_level`), with a dual-curve pressure line on the Memory sparkline and merged directly into the menu bar Memory tile.
  - **Primary NIC & Click-to-Copy LAN IPv4**, Disk I/O rates and session totals, plus **root volume free/total space & used %**.
  - **Battery Health %**, capacity (`mAh`), **`DC-In` input wattage (`PDTR`)**, live whole-machine power (`PSTR`), adapter wattage, cycle count, time remaining, and **system uptime**.
  - **Top 3 Processes** loads on demand and caches complete results for 15 seconds. It uses **`/usr/bin/footprint`** to verify memory use across processes. Timeouts and failed checks show “Partial results” or “No data.” Click Refresh to retry or select a row to focus the app.
- **Settings Tab**:
  - Modern macOS native **`NSSwitch`** toggles that update live **without closing the popover**.
  - Instant in-app **Language** selector, layout/style pickers, unit toggles, refresh interval, collapse options, and Launch at Login (`SMAppService`).

### 4. Built-in Efficiency & Multi-Language
- **Incremental menu bar drawing** — Only changed values and active alerts are redrawn. Icons reuse fixed captions, network arrows, and dividers until the appearance changes. AppKit draws at the local resolution on displays with different backing scales. Sampling intervals stay the same.
- **Coalesced refreshes** — While the main thread is busy, the app queues at most one refresh and keeps the last 60 readings. Charts catch up with valid samples and the menu bar displays the latest reading.
- **On-demand panels** — Opening the popover loads only the selected tab. Reopening within 30 seconds reuses the panel. After that, the window and views are released while the selected tab and metric history are retained.
- **On-Demand Polling & Cached Handles** — Disabled modules are never polled; GPU, Swap, Memory Pressure, `PSTR` system watts, disk space, and LAN IP are only queried when visible or when the dashboard/menu is open. Background ticks skip per-core array allocations (keeping tick baselines warm in-place for instant Overview opening), cache `IOBlockStorageDriver` handles, use generational line caching with cached color spaces for status bar drawing, and release global hotkey handlers safely in `deinit`.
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

1. Download `MenuBarPulse-1.4.0-macos.zip` from [**GitHub Releases**](https://github.com/ht7850142/MenuBarPulse/releases).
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

> **Note on Mac App Store**: Because MenuBarPulse reads live `AppleSMC` core die sensors and power plus deduplicated cross-process `footprint`, it is distributed directly via GitHub rather than the sandboxed Mac App Store.

---

## Usage & Shortcuts

| Action | Result |
| :--- | :--- |
| **Click or Right-click** any monitor item | Toggle unified frosted-glass Dashboard (`Overview` / `Settings`) |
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
| **CPU Die Temperature** | `AppleSMC` (`Te*` / `Tp*` / `Tc*`, max 10 active sensors; `IOHID` fallback excluding `PMU2`) | `≥ 4s` throttled |
| **GPU Utilization, Temp & VRAM** | `IOAccelerator` `PerformanceStatistics` (In-Use & Alloc) + `AppleSMC` (`Tg*`) | Only when GPU module or UI is open |
| **Memory, Cache, Swap & Pressure** | `host_statistics64`, `vm.swapusage`, `kern.memorystatus_vm_pressure_level`, `kern.memorystatus_level` | RAM every tick; Swap/Pressure `≥ 4s` or on UI open |
| **Network Speed & Primary NIC** | `sysctl(NET_RT_IFLIST2)`, `SCDynamicStore`, `getifaddrs` | `1 / 2 / 3s`; IP on UI open |
| **Disk I/O, Temp & Capacity** | `IOBlockStorageDriver`, `AppleSMC` (`TH*` / `TN*`), `URLResourceValues` (`/`) | I/O when visible; space `≥ 30s` on UI open |
| **Battery, Health, Power & DC-In** | `AppleSmartBattery` + `AppleSMC` (`B0AV`, `B0AC`, `PSTR`, `PDTR`, `TB*`) | `≥ 2s`; Health/mAh `≥ 30s`; `PSTR` on AC hold/full or UI open; `PDTR` on UI open (or `PSTR` fallback) |
| **Load Avg, Thermal State & Fan** | `getloadavg`, `ProcessInfo.thermalState`, `AppleSMC` (`FNum` / `F*Ac`) | Only while Overview is open |
| **Deduplicated Top 3 Memory** | `proc_pid_rusage` + `/usr/bin/footprint` (up to 3 groups in parallel) | After 350 ms on Overview (15 s cache), immediate on manual refresh |
| **Global Hotkey (`⌃⌥H`)** | Carbon `RegisterEventHotKey` | Zero polling |
| **Launch at Login** | `SMAppService.mainApp` | Event-driven |

---

## Project Structure

```text
Sources/MenuBarPulse/
├── App/         # main.swift, AppDelegate.swift, DebugCLI.swift (--probe / snapshots)
├── Core/        # L10n.swift, DisplaySettings.swift, Preferences.swift, GlobalHotKey.swift
├── Metrics/     # MetricsModels, MetricsFormatter, DeviceCounters, MetricsHistory, ProcessRanking, SystemMetricsSampler, NetworkMetricsSampler, HardwareMetricsSampler
├── Sensors/     # SMCPowerReader (AppleSMC), ThermalSensorReader (IOHID fallback), GPUMetricsReader
├── StatusBar/   # BarCollapseManager, FloatingMonitorPanel, MonitorBarController, MonitorModuleSpec, MonitorStatusTypes, MonitorStatusRenderer, MonitorModuleDrawing
└── Dashboard/   # DashboardComponents, SparklineView, DashboardPopoverController, Overview/Settings sections
```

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

# Run Debug and Release tests
xcrun swift test
xcrun swift test -c release

# Test atomic installer rollback logic
xcrun swift "$PWD/scripts/install_app.swift" --self-test

# Probe live hardware sensors & process ranking
/Applications/MenuBarPulse.app/Contents/MacOS/MenuBarPulse --probe

# Debug-only headless Retina UI snapshots
xcrun swift build
.build/debug/MenuBarPulse --render-png /tmp/menubar.png
.build/debug/MenuBarPulse --render-showcase-png docs/assets/menubar-showcase.png
.build/debug/MenuBarPulse --render-popover-png /tmp/popover-en.png --lang en
.build/debug/MenuBarPulse --render-popover-png /tmp/popover-zh.png --lang zh-Hans
```

---

## License

Released under the [MIT License](LICENSE). Copyright © 2026 [ht7850142](https://github.com/ht7850142).

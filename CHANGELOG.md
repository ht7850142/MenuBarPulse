# Changelog / 更新日志

## v1.3.0 — 2026-12-20

### English
- **Split CPU & Multi-Sensor Temperatures**: Refactored `CPU` into a clean two-line tile matching `GPU`, split `CPU T` into its own toggleable module, and added optional zero-permission **GPU Temp (`GPU T`)**, **SSD Temp (`SSD`)**, and **Battery Temp (`BAT T`)** via `IOHIDEventSystemClient` / `AppleSMC`.
- **Unified Left & Right Click Dashboard**: Both left-click and right-click now open the same frosted-glass `NSPopover` (`Overview` + symmetrical 5×2 `NSSwitch` `Settings`). Added CPU peak temperature tooltip, removed redundant `StatusMenuController`, and pruned unused `menu.*` localization strings.
- **4-Tier High-Load Color Alerts (Normal = Monochrome)**: Keeps default crisp monochrome during normal use, and automatically tints elevated metrics **Amber Yellow → Orange → Red** (with dark-charcoal inner digits on bright yellow battery fill in Dark Mode, green when charging, and throttled `kern.memorystatus_vm_pressure_level` polling). Enabled by default; switchable back to `Mono` in Settings.

### 简体中文
- **CPU 双行统一与多传感器温度**：`CPU` 改为与 `GPU` 一致的双行排版，`CPU T` 拆为独立开关模块；新增零权限可选 **GPU 温度（`GPU T`）**、**硬盘温度（`SSD`）** 与 **电池温度（`BAT T`）**。
- **左右键菜单彻底统一**：左键、右键统一打开同一个毛玻璃 `NSPopover` 仪表盘（概览 + 5×2 对称 `NSSwitch` 设置网格）；补齐 CPU 峰值温度悬停提示，移除冗余旧菜单及无用词条。
- **4 档高负载字体着色（正常保持原样）**：低负载保持干净单色，偏高变**琥珀黄**、高负载变**橙**、危急变**红**（充电中为绿，深色模式下 25% 黄色电池内字自动切为深炭灰保证清晰度），后台节流读取内存压力等级；默认开启，设置页可随时切回「单色」。

---

## v1.2.0 — 2026-12-20

### English
- **Multi-Language Support**: Added native `.lproj/Localizable.strings` localization for **English**, **简体中文**, **繁體中文**, and **日本語**, with live in-app switching without restarting.
- **Refined CJK Typography**: Added optical font scaling for Chinese/Japanese text across both the status bar battery label and the popover dashboard controls (`NSSegmentedControl`, `NSPopUpButton`, `NSButton`, labels).
- **Modern `NSSwitch` Settings**: Replaced legacy checkboxes in the Settings tab with native mini `NSSwitch` toggles and dynamic appearance-aware hairlines & status badges.
- **Interactive Charts**: Added hover scrubbing (vertical cursor + value/time pill) to all 60-sample sparklines and single-core hover tooltips to the CPU core bar strip.
- **Open-Source Release**: Migrated Bundle ID to `io.github.ht7850142.menubar-pulse`, added MIT `LICENSE`, `.gitignore`, GitHub Actions CI, `scripts/package_release.sh`, and bilingual README with showcase screenshots.

### 简体中文
- **多语言支持**：新增标准 `.lproj/Localizable.strings` 国际化，内置 **English**、**简体中文**、**繁體中文**、**日本語**，支持面板内实时切换免重启。
- **中日韩字号优化**：针对状态栏电池状态词与仪表盘全部控件/文案优化中文视觉字号比例，与数字和英文自然协调。
- **原生 `NSSwitch` 设置页**：升级为系统设置风格的圆角拨动开关，分隔线与压力徽章改用动态绘制，浅深色切换无残留。
- **图表悬停交互**：60 秒折线图支持鼠标悬停逐点读数，单核负载条支持悬停显示核心编号与负载百分比。
- **开源发布就绪**：迁移正式 Bundle ID 为 `io.github.ht7850142.menubar-pulse`，补齐 MIT `LICENSE`、`.gitignore`、GitHub Actions CI、发布打包脚本与双语文档截图。

---

## v1.1.0 — 2026-12-20

### English
- Added frosted-glass **`NSPopover` Dashboard** with 60-sample CoreGraphics sparklines, per-core CPU bars, segmented memory bar, clickable Top 3 processes, and non-closing Settings tab.
- Added **Swap usage** (`vm.swapusage`), **Memory Pressure** level (`kern.memorystatus_vm_pressure_level`), and **Battery Health %**.
- Added optional **GPU utilization** (`IOAccelerator`, off by default to preserve `169pt` bar width).
- Added **Primary Interface filtering** (`SCDynamicStore`) and click-to-copy **LAN IPv4**.

### 简体中文
- 新增原生毛玻璃 **`NSPopover` 仪表盘**，集成 60 秒实时曲线、每核心负载条、分段内存条、可点击 Top 3 进程与免关闭设置页。
- 补充 **Swap 用量**、**内存压力等级** 与 **电池健康度百分比**。
- 新增可选 **GPU 占用率**（默认关闭，保持 `169pt` 紧凑宽度）。
- 新增 **默认路由主网卡过滤** 与 **一键复制局域网 IPv4**。

---

## v1.0.1 — 2026-12-19

### English
- Switched process memory ranking to `/usr/bin/footprint` cross-process deduplication with concurrent prewarm and transient-PID retry.
- Replaced per-second `NSBitmapImageRep` allocation with vector `NSImage(drawingHandler:)` rendering and `512 B/s` network noise floor.
- Added `AppleSMC` 2s live battery & on-demand system wattage (`PSTR`), screen-lock pause, and Low Power Mode throttling.

### 简体中文
- 进程内存排行改为 `/usr/bin/footprint` 跨进程去重（含并发预采与短命子进程重试），杜绝共享内存重复统计。
- 状态栏改为矢量按需绘制并增加 `512 B/s` 网速底噪归零，降低长期内存碎片与重绘开销。
- 接入 `AppleSMC` 2 秒实时电池功率与按需整机功耗（`PSTR`），支持锁屏暂停与低电量降频。

---

## v1.0.0 — 2026-12-18
- Initial release: compact menu bar system monitor (`Single / Dual / Split`) + zero-permission icon collapser.
- 首个版本：超紧凑菜单栏监控（单条 / 双块 / 独立）+ 零权限图标折叠。

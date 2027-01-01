# Changelog / 更新日志

## v1.4.0 — 2027-01-01

### English
- **Modular Single-Source-of-Truth Architecture**: Split display enums and `DisplaySettings` into `Core/DisplaySettings.swift` and added `StatusBar/MonitorModuleSpec.swift` so module visibility keys, localized titles, defaults, and battery requirements live in one place. `PreferencesStore` (`v5 → v6`, preserving all existing user values) and `DashboardSettingsSection` now iterate `MonitorModule.allCases` cleanly with zero string keys.
- **Per-Module Customization**: Added independent style controls inside a dedicated **Module Styles** card:
  - **AC Idle Power**: `System Power (PSTR)`, `Adapter Input (PDTR)`, or `Status Text (Hold/Full)` (`.statusText` skips extra SMC calls completely).
  - **CPU Style**: `Label + %`, vertical `Bar + %`, or `User / Sys` split.
  - **GPU Style**: `Label + %` or vertical `Bar + %`.
  - **Network Style**: `↑ / ↓` or compact `Down`-only.
  - **Disk Style**: `R / W` or compact `Total` combined speed.
- **Zero-Permission Anti-Hide Mode (`FloatingMonitorPanel`)**: Added `Off` / `Auto` / `Float` modes in Settings. In `Auto`, `MonitorBarController.isAnyActiveSlotClipped()` detects menu-bar overflow or notch clipping and automatically shows a draggable, double-click-to-reset translucent floating pill above windows (releasing all panel memory when hidden or `Off`). In `Float`, status bar items are removed and monitoring stays always-on-top.
- **4-Language Parity & Verification**: Added 25 identical keys across `en`, `zh-Hans`, `zh-Hant`, and `ja`, refreshed EN/ZH dashboard previews, and expanded unit tests (`53` Debug / `51` Release tests passing).

### 简体中文
- **模块化单一数据源重构**：拆分 `Core/DisplaySettings.swift`，新增 `StatusBar/MonitorModuleSpec.swift` 统一管理 10 个模块的配置键、标题键、默认开关与电池依赖。`PreferencesStore`（`v5 → v6` 无损保留现有配置）与设置页开关网格均直接遍历 `MonitorModule.allCases`，彻底消除重复硬编码。
- **分模块自定义样式**：设置页新增「分模块样式」卡片，所有模块均可独立定制：
  - **插电暂停口径**：`整机功率 (PSTR)`、`电源输入 (PDTR)` 或 `状态文字 (暂停/满电)`（选择状态文字时完全跳过额外 SMC 查询）。
  - **CPU 样式**：`标签 + 百分比`、竖向 `进度条 + 百分比` 或 `用户 / 系统` 拆分。
  - **GPU 样式**：`标签 + 百分比` 或竖向 `进度条 + 百分比`。
  - **网速样式**：`↑ / ↓` 双行或紧凑 `仅下行`。
  - **磁盘样式**：`读 / 写` 双行或紧凑 `合计` 速率。
- **零权限防隐藏模式（`FloatingMonitorPanel`）**：新增 `关闭` / `自动悬浮` / `始终悬浮` 三档。`自动悬浮` 在菜单标题过长或刘海遮挡状态栏项时自动弹出可拖动、双击复位的置顶毛玻璃悬浮条（隐藏时完全释放内存）；`始终悬浮` 则移除状态栏项保持全程可见。
- **全语言对齐与测试扩充**：4 种语言同步新增 25 组词条，刷新中英文仪表盘预览图，并扩充至 Debug `53` 项 / Release `51` 项测试全部通过。

---

## v1.3.10 — 2027-01-01

### English
- **Live System Wattage on AC Hold / Full (`macmon` Parity)**: When plugged into AC power and not charging (`abs(watts) < 0.5W`, e.g., macOS 80% charge limit or full battery), MenuBarPulse now polls `AppleSMC` `PSTR` on the existing 2-second battery cadence and displays live unsigned whole-system wattage (e.g., `6.4W` / `14W`, matching `macmon`'s `Total`) instead of static `Hold` / `Full` text. Falls back to `PDTR` (`dcInWatts`) if `PSTR` is unavailable, and to `Hold` / `Full` if neither sensor returns data.
- **Cleaner Wattage Rounding**: Adjusted integer rounding threshold from `10.0` to `9.95` across unsigned and signed wattage so `9.96W` formats as `10W` instead of `10.0W`.
- **Tests & Showcase Refresh**: Added `acIdleCompactWattsShowsSystemPowerWithFallbacks()` covering `PSTR`, `PDTR` fallback, `Hold`/`Full` fallback, charging, discharging, and AC heavy-load net drain (`50` Debug / `48` Release tests passing), and refreshed `docs/assets/menubar-showcase.png` to display `AC / 8.6W`.

### 简体中文
- **插电暂停 / 满电时显示整机实时功耗（对齐 `macmon`）**：在接通电源且未充电（`abs(watts) < 0.5W`，如 macOS 80% 充电上限或已满电）时，复用现有 2 秒电池采样窗口读取 `AppleSMC` 整机功耗 `PSTR`（与 `macmon` 的 `Total` 口径一致），在状态栏与概览中直接显示无符号实时瓦数（如 `6.4W` / `14W`）；若 `PSTR` 不可用则回退至 `PDTR`，两者均不可用时回退至 `暂停` / `满电`。
- **功率小数位取整优化**：将整数/一位小数切换阈值由 `10.0` 调整为 `9.95`，避免 `9.96W` 显示为 `10.0W`。
- **单元测试与展示图刷新**：新增 `acIdleCompactWattsShowsSystemPowerWithFallbacks()` 覆盖 `PSTR`、`PDTR` 回退、`暂停` / `满电` 回退及充放电/插电高负载倒扣场景（Debug `50` 项 / Release `48` 项全部通过），并刷新 `docs/assets/menubar-showcase.png` 展示 `AC / 8.6W`。

---

## v1.3.9 — 2027-01-01

### English
- **Five Low-Level Efficiency & Safety Optimizations**:
  - Skipped background `perCoreRatios` computation and per-second `currPerCore` allocations while Overview is closed while updating `prevPerCoreTicks` in place so core bars remain accurate on frame 1 when opened.
  - Cached `IOBlockStorageDriver` handles in `HardwareMetricsSampler` with 30-second refresh, hot-unplug retry, and sleep/deinit cleanup.
  - Reused static `deviceRGB` / `deviceGray` `CGColorSpace` instances and replaced temporary alpha `CGContext` allocation in `SlotCanvas.templateImage` with an immutable `Data` buffer + `CGDataProvider` + `CGImage` (byte-identical pixels across 1x/2x/3x).
  - Upgraded `MonitorModuleDrawing` to a two-generation (`lineCache` + `warmLineCache`) line cache so transient network speeds do not evict hot static labels, and cached battery cutout stroke attributes.
  - Added `deinit` fallback cleanup in `GlobalHotKey` using `nonisolated(unsafe)` Carbon handles.
- **Expanded Tests**: Added unit tests verifying warm in-place CPU baselines, generational line-cache promotion, stroke attribute caching, and `GlobalHotKey` deallocation safety (`49` tests in Debug, `47` in Release).
- **Upgraded Bilingual Documentation**: Added CI badge, transparent two-tier memory reporting (`~10–14 MB` idle / `~23–40 MB` post-dashboard, `< 0.1 MB` app-owned Swift objects, `0` leaks), an objective comparison table, accurate `AppleSMC` core-die temperature details (up to 10 active sensors, matching `macmon`), and the full list of Overview popover metrics.

### 简体中文
- **5 项底层能效与健壮性优化**：
  - 概览面板关闭时跳过单核 `perCoreRatios` 计算与每秒 `currPerCore` 堆分配，原地更新 `prevPerCoreTicks` 基线确保展开首帧即有数据。
  - 在 `HardwareMetricsSampler` 中缓存 `IOBlockStorageDriver` 句柄（30 秒周期刷新，支持热拔插失效重连及休眠/析构释放）。
  - 复用静态 `deviceRGB` / `deviceGray` `CGColorSpace`，并将 `SlotCanvas.templateImage` 中的临时灰度 `CGContext` 替换为不可变像素 `Data` + `CGDataProvider` + `CGImage`（1x/2x/3x 像素完全一致）。
  - 将 `MonitorModuleDrawing` 文本缓存升级为双代机制（`lineCache` + `warmLineCache`），避免高频变动的网速冲掉固定标签，并缓存电池镂空描边属性字典。
  - 为 `GlobalHotKey` 补充 `nonisolated(unsafe)` 句柄的 `deinit` 兜底注销逻辑。
- **补充单元测试**：新增原地 CPU 基线、双代文本缓存晋升、描边属性缓存与 `GlobalHotKey` 析构安全测试（Debug `49` 项 / Release `47` 项全部通过）。
- **升级中英文文档**：补充 GitHub Actions CI 徽章、两段式实测内存说明（纯状态栏 `~10–14 MB` / 点开面板后平台期 `~23–40 MB`，业务对象 `< 0.1 MB`，`0` 泄漏）、同类工具横向对比表、准确的 `AppleSMC` 核心温度说明（最多 10 个活跃核传感器，贴近 `macmon`）以及完整的概览详情清单。

---

## v1.3.8 — 2027-01-01

### English
- **Desktop Mac System Power (`PSTR`) Fix**: Desktop Macs without a built-in battery (Mac mini, Mac Studio, iMac) now read live whole-machine `AppleSMC` `PSTR` power while Overview is open without disrupting the 30s battery-service backoff.
- **Zero-Allocation SMC Key Filtering & Safer Fallback**: Filtered 4-byte SMC key codes directly via `classifySMCTempKeyCode(_:)` before allocating Swift strings (eliminating ~2,390 temp allocations per startup/wake), validated fallback sensor readings in `probeTempKeys`, and closed `Process` pipe handles explicitly in `ProcessRanking.swift`.
- **Smoother Modular Codebase & UI Polish**: Split `SystemMetricsSampler.swift` into `SystemMetricsSampler.swift`, `NetworkMetricsSampler.swift`, and `HardwareMetricsSampler.swift`; eliminated the last `as!` in `SparklineView.swift` (`0` force casts / `try!` / `TODO`s in `Sources/`); stabilized `diskSpaceRow` and `cpuMetaRow` heights to prevent the first-open layout jump; refreshed `docs/assets/menubar-showcase.png` via `--render-showcase-png` and verified all 4 dashboard languages (`en`, `zh-Hans`, `zh-Hant`, `ja`).

### 简体中文
- **修复台式 Mac 整机功耗（`PSTR`）显示**：无内置电池的机型（Mac mini / Mac Studio / iMac）在展开「概览」面板时现可正常读取 `AppleSMC` 整机功耗 `PSTR`，同时保留电池服务 30 秒退避逻辑。
- **SMC 键扫描零临时分配与兜底校验**：在 `discoverDynamicThermalKeys()` 中先用无分配的 `classifySMCTempKeyCode(_:)` 直接过滤 `UInt32` 键码再构造字符串，消除启动/唤醒时约 2390 次临时对象分配；`probeTempKeys` 增加初值有效性校验；`ProcessRanking.swift` 显式关闭管道句柄。
- **进一步模块化与细节打磨**：将 `SystemMetricsSampler.swift` 拆分为 `SystemMetricsSampler`、`NetworkMetricsSampler`、`HardwareMetricsSampler` 三个职责清晰的文件；清除 `SparklineView.swift` 最后一处 `as!`（`Sources/` 实现零 `as!`/`try!`/`TODO`）；固定 `diskSpaceRow` 与 `cpuMetaRow` 占位高度消除首帧跳动；新增 `--render-showcase-png` 刷新首页状态栏展示图，并完成全部 4 语言（简/繁/英/日）面板视觉复核。

---

## v1.3.7 — 2027-01-01

### English
- **Fixed Apple Silicon CPU Core Temperature Bug**: Switched CPU temperature discovery from `IOHID` `PMU`/`PMU2` power-management IC sensors (which read ~10–15°C low on M5) to dynamic **`AppleSMC`** core die sensor discovery (`Te*` E-cores + `Tp*`/`Tc*` P-cores, filtering inactive binned cores and keeping `IOHID` minus `PMU2` only as fallback). Matches `macmon` core readings closely and avoids lazy-loading `IOHIDEventSystemClient` on Apple Silicon.
- **Modular Codebase Refactor**: Split monolithic files (`SystemMetrics.swift`, `DashboardPopoverController.swift`, `MonitorStatusRenderer.swift`, `main.swift`) into clean functional modules under `Sources/MenuBarPulse/{App,Core,Metrics,Sensors,StatusBar,Dashboard}/`, with updated `Core/L10n.swift` resource lookup and dedicated `SensorAndFormatterTests.swift`.
- **Enriched Overview Dashboard (Zero Background Overhead)**: Added popover-only metrics sampled only while Overview is open: CPU Peak / E-Core & P-Core temperatures, fan RPM (when present), thermal-throttle indicator, Load Average (`1m / 5m / 15m`), GPU Render & Tiler stages + `VRAM / Alloc`, Memory file cache & kernel free margin, root disk free/total space & used %, battery `mAh` capacity & `DC-In` wattage (`PDTR`), and system uptime.

### 简体中文
- **修复 Apple Silicon CPU 核心温度偏低 Bug**：将 CPU 温度数据源从 `IOHID` 的 `PMU`/`PMU2` 电源管理芯片传感器（在 M5 上偏低约 10–15°C）切换为动态扫描 **`AppleSMC`** 核心 die 传感器（`Te*` 能效核 + `Tp*`/`Tc*` 性能核，自动剔除未激活核，仅在读不到时回退至排除 `PMU2` 的 `IOHID`）。实测与 `macmon` 一致，且 Apple Silicon 上不再初始化 `IOHIDEventSystemClient`，进一步降低常驻开销。
- **代码模块化拆分重构**：将原本臃肿的单文件（`SystemMetrics.swift`、`DashboardPopoverController.swift`、`MonitorStatusRenderer.swift`、`main.swift`）按职责拆分为 `Sources/MenuBarPulse/{App,Core,Metrics,Sensors,StatusBar,Dashboard}/` 六大模块，并新增 `SensorAndFormatterTests.swift` 单元测试文件。
- **扩充毛玻璃仪表盘详情（后台零额外开销）**：以下数据仅在展开「概览」面板时按需采集：CPU 峰值 / E·P 核温度、风扇转速（若配备）、过热降频提示、系统负载均值（`1/5/15` 分钟）、GPU 渲染与切片阶段及 `显存 / 分配`、内存文件缓存与内核余量、根卷可用/总容量及占用率、电池 `mAh` 容量与 `DC-In` 输入功率（`PDTR`），以及系统运行时长。

---

## v1.3.6 — 2026-12-30

### English
- **Unified 3-in-1 Memory & Pressure Module**: Merged Memory Pressure into the single `Memory` menu bar module with a new default **`Bar + Usage + Pressure`** style (`59pt` tile showing vertical bar, used `%`, used `GB`, and `PR / XX%` pressure side by side) plus a compact **`Bar + Usage % + Pressure %`** option (8 styles total).
- **Symmetrical 5×2 Settings Grid**: Removed the redundant standalone `MEM P` toggle and slot so Settings returns to a clean 5×2 module grid (`Memory` paired with `SSD Temp`).
- **Automatic `v4 → v5` Preferences Migration**: Migrates existing `barPercentAndBytes` and legacy `mbp.showMemoryPressure` configurations seamlessly (promoting pressure-only setups to `pressure` style and removing the legacy key) while preserving other custom styles.

### 简体中文
- **内存占用与压力三合一合并**：将内存压力合并进单个「内存」模块，新增默认样式 **「进度条 + 占用 + 压力」**（`59pt`，左竖条 + 占用% / 容量 + 右 `PR / XX%` 压力并排展示），并新增 **「进度条 + 占用% + 压力%」** 样式（共 8 种可选）。
- **恢复 5×2 对称设置网格**：移除多余的独立「内存压力 (`MEM P`)」开关与状态栏槽位，设置页恢复对称 5×2 模块网格（「内存」与「硬盘温度」同行）。
- **自动 `v4 → v5` 配置迁移**：无感迁移旧版 `barPercentAndBytes` 与 `mbp.showMemoryPressure` 配置（仅开启压力的用户自动切至纯压力样式并清理旧键），保留其余自定义样式。

---

## v1.3.5 — 2026-12-30

### English
- **Memory Pressure Percentage (`100 - kern.memorystatus_level`)**: Reads macOS kernel free-level percentage alongside `kern.memorystatus_vm_pressure_level` (throttled every 4s) to display exact Memory Pressure % matching `memory_pressure -Q` / Activity Monitor.
- **Popover Badge & Dual-Curve Memory Sparkline**: The Memory pressure pill now shows e.g. `Normal 18%` with monospaced digits and a free-margin tooltip; the 60-point Memory sparkline plots pressure % as a secondary status-tinted curve with uptime-aligned hover scrub.
- **New Menu Bar Options**: Added `Bar + Pressure % + Size` and `Pressure %` memory styles plus an optional standalone **`MEM P` (`Mem Pressure`)** toggle module (off by default to preserve the `196pt` width).
- **Redraw Optimization**: Skips redundant `NSTextField` updates on unchanged popover values and stabilizes pill badge width with monospaced digits.

### 简体中文
- **新增内存压力百分比**：复用现有 4 秒节流窗口读取内核 `kern.memorystatus_level`，按 `100 - 可用余量%` 计算内存压力百分比（与 `memory_pressure -Q` 及活动监视器口径一致）。
- **概览徽章与双曲线历史图**：内存压力徽章现显示如「正常 18%」（等宽数字不抖动，悬停显示可用余量）；60 点内存折线图新增按压力等级着色的压力曲线，悬停同时读出已用%与压力%。
- **新增状态栏样式与独立模块**：内存样式新增「进度条 + 压力% + 大小」与「压力百分比」，并新增可选独立模块 **「内存压力 (`MEM P`)」**（默认关闭，保持 `196pt` 宽度）。
- **界面重绘精简**：面板文本未变化时跳过赋值，避免每秒无效重排。

---

## v1.3.4 — 2026-12-21

### English
- **Incremental Menu Bar Redraw**: Reuses static captions, arrows, and dividers to redraw only changed values and alert tiles while supporting mixed-DPI displays cleanly.
- **Coalesced UI Updates & Real Sample Timestamps**: Coalesces main-thread refreshes under heavy load (retaining up to 60 recent samples) and records actual sample timestamps so sparkline hover scrub stays accurate across interval changes and sleep/lock pauses.
- **Refined Alert Thresholds & Pressure-Driven Memory Alerts**: Memory alerts now follow macOS memory pressure (`Normal / Warning / Critical`) rather than raw usage percentage; updated thresholds for CPU load (`60% / 75% / 90%`), CPU temp (`65°C / 80°C`), and SSD temp (`60°C / 70°C`).
- **Resilient Process Ranking & On-Demand Popover**: Defers Overview process ranking by 350 ms with up to 3 concurrent `footprint` prewarms, marks partial/failed queries clearly for one-click retry, constructs only the active popover tab on first open, and releases closed popover views after 30 seconds.
- **Expanded Test Coverage**: Added `StabilityTests.swift` and expanded `RegressionTests.swift` covering incremental rendering, mixed-scale displays, sensor validation, coalesced updates, and real-timestamp history.

### 简体中文
- **菜单栏局部更新**：复用固定标题、网速箭头与分隔线，仅重绘变化数值和告警项，并支持多屏不同缩放比例下的原生绘制。
- **刷新任务合并与真实采样时间戳**：主线程繁忙时自动合并待执行刷新（保留最近 60 次样本），折线图悬停读数按真实采样时间计算距今秒数，切换刷新间隔或锁屏暂停后依然准确。
- **告警规则与内存压力优化**：内存告警改为完全跟随 macOS 系统内存压力（正常 / 偏高 / 严重），不再仅因占用率高误报；同步优化 CPU 负载（`60% / 75% / 90%`）、CPU 温度（`65°C / 80°C`）与 SSD 温度（`60°C / 70°C`）提醒阈值。
- **进程排行与面板按需加载优化**：概览停留 350 ms 后再触发进程排行（最多并发预采 3 组），核对不完整时清晰标注“部分结果”并支持一键刷新重试；首次打开面板仅创建当前标签页，关闭 30 秒后释放弹窗视图。
- **稳定性回归测试扩充**：新增 `StabilityTests.swift` 并扩充 `RegressionTests.swift`，覆盖局部重绘、多屏缩放、异常传感器过滤、慢 UI 合并与真实时间戳曲线。

---

## v1.3.2 — 2026-12-20

### English
- **Crisp Status Bar Captions in Alert Mode**: Replaced muddy `NSColor.secondaryLabelColor` with calibrated high-contrast ink singletons (`white 0.80` in Dark Mode, `black 0.74` in Light Mode) and bumped caption size to `7.2pt` so `CPU`, `CPU T`, `GPU`, `SSD`, `AC`, `BAT T`, arrows, and outlines stay sharp on translucent colored menu bars.
- **Fixed Invisible Battery Percentage in Dark Mode**: When another module triggers a color alert (`isTemplate = false`), a normal unaccented battery now preserves transparent inner-digit cutout instead of drawing white digits on white fill.
- **Audit Hardening**: Prevented `reloadLocalization()` from detaching `popover.contentViewController = nil` while open, guarded subprocess timeout `SIGKILL` against non-positive PIDs, avoided fabricating a `0%` battery snapshot when only `BAT T` is enabled, and cached per-second popover CPU topology & battery SF Symbol lookups.

### 简体中文
- **修复彩色告警模式下标题发灰模糊**：将非模板状态栏图标里的 `secondaryLabelColor` 替换为高对比度静态墨色常量（深色模式 `white 0.80`、浅色模式 `black 0.74`），并将标题字号微调至 `7.2pt`，确保 `CPU`、`CPU T`、`GPU`、`SSD`、`AC`、`BAT T` 与箭头/分隔线在蓝灰半透明菜单栏上清晰锐利。
- **修复深色模式下电池 `80` 白底白字不可见**：当其他指标触发变色导致整个槽位切为非模板图时，正常状态的电池现在保留原生透明镂空数字，不再出现白底白字。
- **代码全面审计加固**：修复弹窗打开状态下切换语言时 `contentViewController = nil` 的隐患、为超时 `SIGKILL` 增加 `pid > 0` 保护、避免仅开启 `BAT T` 时伪造 `0%` 电池状态，并缓存仪表盘每秒刷新的核心拓扑文本与电池 SF Symbol。

---

## v1.3.1 — 2026-12-20

### English
- **Critical 100% CPU Hotfix**: Eliminated an AppKit `NSStatusItem` replicant redraw loop triggered when high-load color alerts (`pressureColor`) were active. AppKit temporarily toggles `effectiveAppearance` while snapshotting non-template status items, which previously re-fired KVO and forced continuous `button.image` replacement.
- **Native Dynamic Status Bar Rendering**: Status bar images now resolve semantic colors and dark/light battery digit contrast directly against `NSAppearance.currentDrawing()` with bounded text-attribute caching — zero KVO listeners and zero feedback loops.
- **Lower Idle Memory Footprint**: Lazy-loaded the Settings tab on demand and added a 30-second idle teardown for the closed popover view hierarchy, keeping background memory footprint around ~15–20 MB.

### 简体中文
- **严重 100% CPU 死循环紧急修复**：修复开启高负载着色（`pressureColor`）后触发的 AppKit `NSStatusItem` 副本快照死循环。此前 AppKit 为彩色图标生成快照时会临时切换 `effectiveAppearance`，反复触发 KVO 强制替换 `button.image`。
- **原生动态绘制**：状态栏图标改为绘制时直接跟随 `NSAppearance.currentDrawing()` 解析语义色与深浅色电池内文字反色，并扩展文本属性缓存，彻底移除易引发循环的 KVO 监听。
- **降低常驻内存开销**：设置页改为切换 Tab 时懒加载，弹窗关闭 30 秒后自动释放视图层级，常驻内存回落至约 15–20 MB。

---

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

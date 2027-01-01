<div align="center">

<img src="docs/assets/icon.png" width="112" height="112" alt="MenuBarPulse 图标" />

# MenuBarPulse

**极致轻量的原生 macOS 菜单栏系统监控与零权限图标折叠工具**

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white)](https://github.com/ht7850142/MenuBarPulse/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](Package.swift)
[![AppKit](https://img.shields.io/badge/UI-Pure%20AppKit-0A84FF)](Sources/MenuBarPulse)
[![CI](https://github.com/ht7850142/MenuBarPulse/actions/workflows/ci.yml/badge.svg)](https://github.com/ht7850142/MenuBarPulse/actions/workflows/ci.yml)
[![整包体积](https://img.shields.io/badge/%E6%95%B4%E5%8C%85-~860%20KB-34C759)](https://github.com/ht7850142/MenuBarPulse/releases)
[![权限要求](https://img.shields.io/badge/%E6%9D%83%E9%99%90-%E9%9B%B6%E6%9D%83%E9%99%90-30D158)](#零权限架构与底层-api)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English](README.md) · **简体中文**

[界面预览](#界面预览) · [核心特性](#核心特性) · [安装方式](#安装方式) · [使用与快捷键](#使用与快捷键) · [零权限架构](#零权限架构与底层-api) · [多语言与贡献](#多语言与贡献翻译) · [更新日志](CHANGELOG.md)

</div>

---

## 为什么做 MenuBarPulse？

市面上的 macOS 菜单栏工具往往需要二选一：功能全的监控软件占用不少内存、在刘海屏上拉得很宽；而图标折叠工具又常依赖屏幕录制、辅助功能权限和私有 API，系统一升级就容易出问题。

**MenuBarPulse** 把「**超紧凑常驻系统监控（默认 `222pt` 内存/压力三合一，可选 `196pt` 紧凑样式）**」和「**按需零权限应用图标折叠**」融合进一个纯 **Swift + AppKit** 原生应用——无 Electron、无 SwiftUI 运行时开销、零第三方依赖。

---

## 界面预览

### 毛玻璃仪表盘（`NSPopover`）—— 概览与原生 `NSSwitch` 设置（浅色 / 深色）

<p align="center">
  <img src="docs/assets/dashboard-zh.png" width="100%" alt="MenuBarPulse 中文仪表盘预览（浅色与深色）" />
</p>

### 极致紧凑状态栏与智能高负载着色（默认 `222pt` / 可选 `196pt` 紧凑样式）

<p align="center">
  <img src="docs/assets/menubar-showcase.png" width="540" alt="MenuBarPulse 状态栏预览" />
</p>

---

## 实测表现

在 Apple M5（`macOS 27.3.1`，Release `v1.4.0`）上的实测数据：

| 指标 | 实测值 |
| :--- | :--- |
| **应用整包体积** | `860 KB`（可执行文件 `534 KB` + 图标 `268 KB` + 4 语言包） |
| **发布压缩包（`.zip`）** | 约 `514 KB` |
| **常驻内存（`footprint`）** | 仅状态栏闲置 **`~10–14 MB`**；点开毛玻璃「概览 / 设置」面板后封顶于 **`~23–40 MB`** 平台期* |
| **业务代码自身内存** | **`< 0.1 MB`**（连续运行数小时 `0 MB` 增长；面板关闭 30 秒后释放视图） |
| **闲置 CPU 占用** | `0.0% – 0.4%`（息屏 / 锁屏 / 休眠自动归 `0%`） |
| **内存泄漏（`leaks`）** | `0 leaks for 0 total leaked bytes` |
| **默认状态栏宽度** | `222.0 pt`（网速 + `CPU` + `CPU T` + 内存/压力三合一 + 电池/功率；可选紧凑 `196.0 pt` 样式） |
| **系统权限要求** | **零权限**（无需辅助功能、屏幕录制或联网权限） |
| **第三方依赖** | **零依赖** |

> *从 `~10–14 MB` 上升到 `~23–40 MB` 属于一次性系统缓存加载：首次打开包含原生 `NSSwitch` / `NSSegmentedControl` / CoreUI / Metal / CoreSVG 图标的弹窗时，macOS 会保留框架缓存及堆碎片。反复开关弹窗或长跑数小时均稳定在平台期，`0` 泄漏。

### 与同类工具对比

| 工具 | 包体积 | 典型内存* | 系统权限 | 监控 + 折叠二合一 | 第三方依赖 | 开源协议 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **MenuBarPulse** | **`860 KB`** | **`~10–14 MB`** 闲置（打开面板后 `~23–40 MB`） | **零权限** | **支持（二合一）** | **零依赖** | MIT |
| Stats | 较大套件 | 较高（多模块） | 无 / 可选 | 仅监控 | 有 | MIT |
| iStat Menus | 较大套件 | 较高（含后台守护） | 可选 / 辅助进程 | 仅监控 | 商业闭源 | 专有 |
| Hidden Bar | 轻量 | 较低 | 零权限 | 仅折叠 | 极少 | MIT |
| Ice | 中等 | 中等 | 屏幕录制（macOS 15+） | 仅折叠 | 有 | GPL-3.0 |

> *基于常见默认配置的定性参考对比，具体占用随启用模块和 macOS 版本变化。

---

## 核心特性

### 1. 超紧凑状态栏监控（始终常驻）
- **分模块自定义样式** — 每个核心监控模块均可在设置页独立配置显示风格：
  - **网速**：`↑ / ↓` 双行或紧凑 `仅下行`（带 `< 512 B/s` 底噪归零与主网卡 / 全部物理网卡切换）。
  - **磁盘读写**：`读 / 写` 双行或紧凑 `合计` 总速率。
  - **CPU**：`标签 + 百分比`、竖向 `进度条 + 百分比` 或 `用户 / 系统`（`U` / `S`）拆分。
  - **GPU**：`标签 + 百分比` 或竖向 `进度条 + 百分比`。
  - **内存**：8 种样式（默认三合一 `进度条 + 占用 + 压力`）。
  - **电池与插电暂停**：3 种电池样式，且可自由切换**插电暂停**功率口径（`整机功率 (PSTR)`、`电源输入 (PDTR)` 或 `状态文字 (暂停/满电)`）。
- **零权限防隐藏模式** — 支持 `关闭`、`自动悬浮`（检测到菜单标题过长或刘海遮挡状态栏项时自动弹出可拖动置顶毛玻璃悬浮条，空间恢复后自动隐藏并释放内存）与 `始终悬浮`（移除状态栏项，全程置顶显示）。双击悬浮条即可复位位置。
- **实时网速** — 双行 `↑ / ↓` 等宽数字，自带 `< 512 B/s` 底噪归零防止无效重绘；支持**仅主网卡（默认路由，VPN `utun*` 自动回退物理网卡）**或**全部物理网卡**统计。
- **CPU 占用（`CPU`）与独立 CPU 温度（`CPU T`）** — `CPU` 采用与 `GPU` 完全一致的干净双行排版，温度拆分为独立模块，动态扫描 **`AppleSMC` 核心 die 传感器**（`Te*` 能效核 + `Tp*`/`Tc*` 性能核，最多 10 个活跃核传感器，与 `macmon` 误差 `< 1°C`——主动规避 `IOHID PMU2` 偏低 10–15°C 问题，且在 Apple Silicon 上完全不初始化 `IOHIDEventSystemClient`；4 秒节流）。
- **内存与压力** — 对齐活动监视器口径（`App + 联动 + 压缩`），默认将占用与 macOS 内核压力（`100 - kern.memorystatus_level`，以 `PR / XX%` 紧贴展示）合并为单个**进度条 + 占用 + 压力**模块，共提供 8 种样式（含紧凑的「进度条 + 压力% + 大小」「进度条 + 占用% + 压力%」「进度条 + 百分比 + 大小」）。
- **电池与 SMC 秒级功耗** — 电池内显电量（带防遮挡镂空）+ 充电闪电 + **`AppleSMC` 2 秒实时功率**（放电 `-W` / 充电 `+W`；插电暂停/满电如 macOS 80% 充电上限时，直接显示 **`AppleSMC` 整机实时功率 `PSTR`**，口径对齐 `macmon` 的 `Total`，不可用时自动回退至 `PDTR` 或 `暂停` / `满电`）。
- **可选模块（5×2 对称开关网格）** — 支持按需开启**磁盘读写（`R / W`）**、**GPU 占用（`GPU`）**、**GPU 温度（`GPU T`）**、**硬盘温度（`SSD`）** 与 **电池温度（`BAT T`）**，默认关闭。
- **智能高负载着色（正常保持黑白原样）** — 日常低负载保持干净单色，升高时字体/进度条自动按阈值变色：

| 指标 | 正常（单色） | 偏高（琥珀黄） | 高负载（橙） | 危急（红） |
| :--- | :--- | :--- | :--- | :--- |
| **CPU 占用** | `< 60%` | `60% – 74%` | `75% – 89%` | `≥ 90%` |
| **GPU 占用** | `< 50%` | `50% – 74%` | `75% – 89%` | `≥ 90%` |
| **macOS 内存压力** | 正常 | 偏高 | — | 严重 |
| **电池（放电时）** | `> 30%` | `21% – 30%` | `11% – 20%` | `≤ 10%` |
| **CPU 温度** | `< 65°C` | `65 – < 80°C` | — | `≥ 80°C` |
| **GPU 温度** | `< 65°C` | `65 – 74°C` | `75 – 89°C` | `≥ 90°C` |
| **硬盘温度（SSD）** | `< 60°C` | `60 – < 70°C` | — | `≥ 70°C` |
| **电池温度（BAT T）** | `< 35°C` | `35 – 37°C` | `38 – 44°C` | `≥ 45°C` |

> 内存占用率、容量和可选压力百分比（`100 - kern.memorystatus_level`，与 `memory_pressure -Q` 一致）照常显示，只有系统内存压力等级会触发内存告警。压力不可用时徽章显示「—」。温度按未舍入的摄氏度读数判断。SSD 使用 HID 或 SMC 传感器，60°C 和 70°C 是应用提醒值，具体硬盘的控制器阈值可能不同。
>
> *充电中电池与功率显示绿色；设置中仍可随时切回「原生单色」。*
- **三种排布方式** — **紧凑单条**（最省空间）、**紧凑双块**（核心 + 电池）、**全部独立分块**（均可按住 `⌘` 自由拖动）。

### 2. 零权限应用图标折叠（按需显隐）
- 采用纯动态占位 `NSStatusItem` 原理，无私有 API、不弹屏幕录制或辅助功能授权。
- 按住 `⌘` 将任意第三方应用图标拖到竖线 `|` 左侧，即可一键收起/展开。
- 支持**点击切换**、**悬停自动展开**、**自动收起延时**（`5 / 10 / 30 秒`）以及**全局快捷键 `⌃⌥H`**。
- 关闭折叠功能后，状态栏不残留任何占位图标。

### 3. 原生毛玻璃仪表盘（`NSPopover`）
- **概览页**：
  - **60 点 CoreGraphics 实时折线图**（CPU / GPU / 内存 / 网速上下行双线）。悬停查看数值时，按实际采样时间显示距今多少秒。变更刷新间隔或锁屏暂停后，旧数据仍保留原来的采样时间。
  - **每核心实时负载条**（悬停显示单核百分比），顶部副标题展示芯片型号与大小核拓扑（如 `Apple M5 · 10核 (4大+6能效)`），并显示 **CPU 峰值与 E/P 核温度**、**风扇转速**（配备风扇时）、过热降频提示及 **系统负载均值（`1/5/15` 分钟）**。
  - **GPU 阶段与显存详情** — 展示 Render / Tiler 利用率及 `已用 / 分配` 统一显存。
  - **活动监视器同款三色分段内存条**（App / 联动 / 压缩）+ **Swap 用量** + **文件缓存与内核可用余量** + **内存压力等级与百分比徽章**（如「正常 18%」，按 `100 - kern.memorystatus_level` 计算），并在内存曲线中叠加压力百分比折线，状态栏压力已直接合并进「内存」模块。
  - **主网卡与一键复制局域网 IPv4**、磁盘读写速率与本次累计吞吐，以及 **根卷可用 / 总容量与占用率**。
  - **电池健康度 %**、容量（`mAh`）、**`DC-In` 输入功率（`PDTR`）**、整机实时功耗（`PSTR`）、电源适配器瓦数、循环次数、预计时间与 **系统运行时长**。
  - **Top 3 进程排行**。按需采集，完整结果缓存 15 秒。多进程应用通过 **`/usr/bin/footprint`** 核对内存占用。查询超时或核对失败时标明“部分结果”或“暂无数据”，可点击刷新重试。点击排行条目可激活应用。
- **设置页**：
  - 采用 macOS 系统设置风格的原生 **`NSSwitch` 拨动开关**，连续调整**不会自动关闭面板**。
  - 内置**实时语言切换**、排布/样式/单位/刷新率、折叠配置与开机自启（`SMAppService`）。

### 4. 极低功耗与多语言排版精调
- **菜单栏局部更新** — 复用固定标题、网速箭头和分隔线，只重画变化的内容及彩色告警项。切换深浅色时重新绘制，同时使用不同缩放比例的显示器时由 AppKit 按实际分辨率绘制。采样间隔保持不变。
- **刷新任务合并** — 主线程繁忙时最多保留一个待执行的刷新任务和最近 60 次读数。恢复后曲线补入有效样本，菜单栏直接显示最新读数。
- **面板按需加载** — 首次打开只创建当前标签页。关闭后 30 秒内再次打开可复用面板，超时后释放弹窗和视图，下次打开仍保留标签选择和监控历史。
- **按需轮询与句柄缓存** — 未开启模块零轮询；GPU、Swap、内存压力、整机功耗、磁盘空间与局域网 IP 仅在开启对应项或展开面板时读取。后台采样跳过单核数组分配（原地保留基线确保展开首帧即有数据），复用 `IOBlockStorageDriver` 句柄，状态栏绘图使用静态色彩空间与双代文本缓存，并在 `GlobalHotKey.deinit` 中兜底注销快捷键句柄。
- **智能休眠与低电量降频** — 系统休眠、息屏、锁屏、切换用户时自动暂停；开启系统低电量模式自动将采样间隔放宽一倍。
- **4 语言与中文字号光学优化** — 内置 **简体中文**、**繁體中文**、**English**、**日本語**，专门针对中日韩字符调整了状态栏与控件字号比例，避免中文显得臃肿。

---

## 系统要求

- **macOS 14.0（Sonoma）** 及以上版本
- 推荐 **Apple Silicon**（以获取核心温度、`AppleSMC` 实时功率与 GPU 占用）
- **Xcode 16+**（仅源码编译时需要）

---

## 安装方式

### 方式一：直接下载发布包（推荐）

1. 前往 [**GitHub Releases**](https://github.com/ht7850142/MenuBarPulse/releases) 下载 `MenuBarPulse-1.4.0-macos.zip`。
2. 解压并将 `MenuBarPulse.app` 拖入「应用程序（`/Applications`）」。
3. 由于开源包采用 ad-hoc 自签名（未经付费 Apple Developer ID 公证），首次运行前在终端执行一次：

```zsh
xattr -cr /Applications/MenuBarPulse.app
open /Applications/MenuBarPulse.app
```

### 方式二：源码一键编译安装

```zsh
git clone https://github.com/ht7850142/MenuBarPulse.git
cd MenuBarPulse
./scripts/install.sh
```

`install.sh` 会自动编译精简 Release 包（`-Osize -disable-reflection-metadata -dead_strip`），将旧版备份至 `Backups/MenuBarPulse.previous.zip`，原子交换安装到 `/Applications/MenuBarPulse.app`（启动失败自动回退），并清理 `dist/MenuBarPulse.app` 确保聚焦搜索仅保留唯一结果。

如需打包带 SHA-256 校验码的版本发布压缩包：

```zsh
./scripts/package_release.sh
```

> **关于 Mac App Store**：由于工具需要读取实时 `AppleSMC` 核心温度与功耗，并执行跨进程 `footprint` 内存去重，受限于 App Store 沙盒规则，目前采用 GitHub 开源直发模式。

---

## 使用与快捷键

| 操作 | 效果 |
| :--- | :--- |
| **左键或右键点击**任意监控项 | 统一打开/收起毛玻璃仪表盘（概览 / 设置） |
| **按住 `⌘` 拖动** | 调整监控模块顺序，或将其他应用图标拖到 `\|` 左侧折叠 |
| **点击 `‹ / ›`**（或按 `⌃⌥H`） | 展开 / 收起被折叠的应用图标 |
| **悬停在折线图 / 核心条上** | 查看历史某秒精确数值 / 单核占用率 |
| **点击局域网 IPv4 地址** | 一键复制到剪贴板 |
| **点击 Top 3 进程行** | 切换激活该应用（后台进程则打开活动监视器） |

---

## 零权限架构与底层 API

| 指标 | macOS 原生 API | 采样策略 |
| :--- | :--- | :--- |
| **CPU 总负载 / 单核负载** | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` | `1 / 2 / 3 秒` 可选 |
| **CPU 核心温度** | `AppleSMC`（`Te*` / `Tp*` / `Tc*`，最多 10 个活跃核传感器；排除 `PMU2` 的 `IOHID` 兜底） | `≥ 4 秒` 节流 |
| **GPU 利用率 / 温度 / 显存** | `IOAccelerator` `PerformanceStatistics`（已用/分配）+ `AppleSMC`（`Tg*`） | 仅开启模块或展开面板时 |
| **内存 / 缓存 / Swap / 压力** | `host_statistics64`、`vm.swapusage`、`kern.memorystatus_vm_pressure_level`、`kern.memorystatus_level` | 常规每秒；Swap/压力 `≥ 4 秒` 或展开时 |
| **实时网速 / 主网卡 / IP** | `sysctl(NET_RT_IFLIST2)`、`SCDynamicStore`、`getifaddrs` | `1 / 2 / 3 秒`；IP 展开时读取 |
| **磁盘读写 / 温度 / 空间** | `IOBlockStorageDriver`、`AppleSMC`（`TH*` / `TN*`）、`URLResourceValues`（`/`） | 读写按需；空间 `≥ 30 秒` 且展开时 |
| **电池 / 健康度 / 功耗 / 输入** | `AppleSmartBattery` + `AppleSMC`（`B0AV` / `B0AC` / `PSTR` / `PDTR` / `TB*`） | `≥ 2 秒`；健康度/mAh `≥ 30 秒`；`PSTR` 在插电暂停/满电或展开时采集；`PDTR` 在展开或 `PSTR` 不可用时兜底 |
| **系统负载 / 降频 / 风扇** | `getloadavg`、`ProcessInfo.thermalState`、`AppleSMC`（`FNum` / `F*Ac`） | 仅展开「概览」时 |
| **去重内存 Top 3 排行** | `proc_pid_rusage` + `/usr/bin/footprint`（最多并发预采 3 组） | 概览停留 350 毫秒后按需加载（缓存 15 秒），手动刷新立即执行 |
| **全局快捷键（`⌃⌥H`）** | Carbon `RegisterEventHotKey` | 零轮询 |
| **开机自动启动** | `SMAppService.mainApp` | 事件驱动 |

---

## 项目模块结构

```text
Sources/MenuBarPulse/
├── App/         # main.swift、AppDelegate.swift、DebugCLI.swift（--probe / 无头预览）
├── Core/        # L10n.swift、DisplaySettings.swift、Preferences.swift、GlobalHotKey.swift
├── Metrics/     # MetricsModels、MetricsFormatter、DeviceCounters、MetricsHistory、ProcessRanking、SystemMetricsSampler、NetworkMetricsSampler、HardwareMetricsSampler
├── Sensors/     # SMCPowerReader（AppleSMC）、ThermalSensorReader（IOHID 兜底）、GPUMetricsReader
├── StatusBar/   # BarCollapseManager、FloatingMonitorPanel、MonitorBarController、MonitorModuleSpec、MonitorStatusTypes、MonitorStatusRenderer、MonitorModuleDrawing
└── Dashboard/   # DashboardComponents、SparklineView、DashboardPopoverController、Overview / Settings 分区
```

---

## 多语言与贡献翻译

所有界面文案集中于 `Resources/<语言代码>.lproj/Localizable.strings`：

| 语言 | 文件路径 |
| :--- | :--- |
| English（源语言） | `Resources/en.lproj/Localizable.strings` |
| 简体中文 | `Resources/zh-Hans.lproj/Localizable.strings` |
| 繁體中文 | `Resources/zh-Hant.lproj/Localizable.strings` |
| 日本語 | `Resources/ja.lproj/Localizable.strings` |

欢迎 PR 补全或新增其他语言：复制 `en.lproj/Localizable.strings` 翻译 value（保留 key 和 `%d`/`%@`/`%.1f` 占位符），本地运行 `plutil -lint` 与 `xcrun swift test` 即可自动校验全语言键一致性。

---

## 开发与验证

```zsh
# 校验 Info.plist 与全部多语言字符串文件
plutil -lint Resources/Info.plist Resources/*.lproj/Localizable.strings

# 运行 Debug 和 Release 测试
xcrun swift test
xcrun swift test -c release

# 自检原子安装与失败回退逻辑
xcrun swift "$PWD/scripts/install_app.swift" --self-test

# 主动探针采样（核验传感器与去重排行）
/Applications/MenuBarPulse.app/Contents/MacOS/MenuBarPulse --probe

# Debug 专用无头 Retina UI 预览渲染
xcrun swift build
.build/debug/MenuBarPulse --render-png /tmp/menubar.png
.build/debug/MenuBarPulse --render-showcase-png docs/assets/menubar-showcase.png
.build/debug/MenuBarPulse --render-popover-png /tmp/popover-zh.png --lang zh-Hans
.build/debug/MenuBarPulse --render-popover-png /tmp/popover-en.png --lang en
```

---

## 开源协议

基于 [MIT License](LICENSE) 开源。Copyright © 2026 [ht7850142](https://github.com/ht7850142)。

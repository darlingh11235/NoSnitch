# No Snitch 🛡️

> **No silent snooping on your Mac.**  
> 专为 **Apple Silicon (M 系列芯片)** macOS 原生打造的轻量级应用隐私权限与传感器调用审计工具（Swift 6 + SwiftUI）。

![Platform](https://img.shields.io/badge/platform-macOS%2026%2B%20(Apple%20Silicon)-black)
![Swift](https://img.shields.io/badge/Swift-6.2-orange)
![License](https://img.shields.io/badge/license-MIT-blue)

**No Snitch** 常驻于 macOS 顶部菜单栏，在不关闭 SIP（系统完整性保护）、零网络上传的前提下，以极低功耗实时监听并记录 Mac 上各类应用对敏感硬件与隐私权限的每一次调用与授权变更。

---

## ✨ 核心特性

- **🎥 实时硬件传感器监听（精准到进程）**
  - **麦克风 (`CoreAudio`)**：利用 macOS 原生 `AudioHardwareProcessObject` 属性回调，零轮询精准识别正在采集音频输入的具体 `PID` 与 `Bundle ID`。
  - **摄像头 (`CoreMediaIO` + Unified Log)**：硬件状态回调结合系统统一日志归因，实时追踪摄像头开启、关闭与调用方。
  - **录屏与定位 (`ScreenCaptureKit` / `locationd`)**：流式捕获屏幕录制与定位服务的会话起止。
- **🔐 TCC 隐私授权审计、多行 `msgID` 事务关联与变更 Diff**
  - 基于 `DispatchSource` 文件系统事件驱动，只读监控 `TCC.db`（相册、通讯录、日历、提醒事项、文件与文件夹、完全磁盘访问、辅助功能、输入监控、自动化等），一旦有应用新增、修改或被撤销权限，立即生成「授权变更」审计记录。
  - 内置 `TCCTransactionCorrelator` 按 `msgID` 关联 macOS 26 `tccd` 多行 XPC 事务日志（`SEND` / `AUTHREQ_CTX` / `AUTHREQ_SUBJECT` / `AUTHREQ_RESULT`），严格区分应用后台静默 **状态预检（`preflight`）** 与真实 **获权调用**，零虚报、零重复计数。
- **⚡ Apple Silicon (M 系列芯片) 专项优化**
  - 纯原生 `arm64` 编译，无跨架构转译或 Electron/Web 容器开销。
  - 所有采集队列、日志解析、文件监听与 SQLite 写入均调度于 `.utility` QoS，优先运行在 **能效核心（E-Cores）**，避免唤醒性能核心。
  - 会话聚合引擎将连续占用自动合并为「开始–结束–持续时长」，默认折叠 Apple 系统内置进程噪音（支持一键切换查看系统进程与原始高频明细）。
- **🧩 可选单向只读特权助手 (`NoSnitchHelper`)**
  - 保持 SIP 开启即可工作；默认以普通用户态运行。
  - 提供一键安装/卸载的可选 `LaunchDaemon` 后台助手，采用 **单向只读 Unix Domain Socket 遥测设计**（不接受任何来自客户端的控制或执行指令），用于补全系统级 `/Library/Application Support/com.apple.TCC/TCC.db`（录屏、完全磁盘访问、辅助功能、输入监控等全局授权）的监控。
- **📊 Liquid Glass 四视图原生审计面板 + 灵动菜单栏控制舱**
  - **macOS 26 原生烟熏琉璃 Liquid Glass 设计语言**：全面原生编译于 `macOS 26 SDK`，采用桌面透光窗体（`NSVisualEffectView` `.behindWindow` 烟熏暗色景深 + 焦散微光）、无分割线悬浮圆角玻璃侧栏岛、`.safeAreaBar` 悬浮折射顶栏与 `NSGlassEffectView` 高光折射边框，并通过 `KeepAliveTabDeck` 实现零重建极速切页。
  - **态势总览仪表盘（Swift `Charts`）**：核心隐私指标 Bento 卡、24h / 7 天分时敏感权限趋势柱状图、高频调用应用排行与近期授权变更速览。
  - **视觉时间轴审计流**：悬浮玻璃筛选舱、按日期分组的时间轨迹轴、占用时长进度条、一键展开后台预检明细、悬停快捷静默/跳设置，以及右侧滑出式 Liquid Glass 详情抽屉。
  - **双模应用权限矩阵**：支持一键切换「真·二维交叉矩阵表」（应用 × 9 大全维度核心隐私列横向对比）与「应用隐私卡片网格」，点击应用滑出完整权限与近期活动档案。
  - **灵动菜单栏弹窗 + 专属琉璃图标**：顶栏动态传感器状态图标、呼吸灯实时硬件雷达卡、24h 微型活动火花图，以及内置「深空琉璃护盾 + 侦测之眼」多分辨率 `.icns` 图标。
  - **规则与系统设置**：支持按权限类别配置桌面告警通知、从已发现应用一键加入通知白名单、开机自启、90 天滚动保留，以及导出 **CSV / JSON** 审计报告。

---

## 🏗️ 架构概览

```mermaid
flowchart LR
    subgraph Collectors["事件驱动采集层 (.utility E-Cores)"]
        CA["CoreAudio ProcessObject\n(麦克风 PID/BundleID)"]
        CMIO["CoreMediaIO\n(摄像头硬件状态)"]
        UL["Unified Log Stream\n(TCC / 定位 / 录屏 / 归因)"]
        TCCU["DispatchSource Watcher\n(用户级 TCC.db)"]
        HELPER["NoSnitchHelper (可选 LaunchDaemon)\n(系统级 TCC.db 单向只读遥测)"]
    end

    AGG["SessionAggregator\n(会话合并 · 归因升级 · 突发去重)"]
    DB[("本地 SQLite (WAL)\n~/Library/Application Support/NoSnitch")]
    UI["Liquid Glass 菜单栏 + 四视图主面板\n(Swift Charts 总览 · 视觉时间轴 · 二维矩阵)"]

    CA --> AGG
    CMIO --> AGG
    UL --> AGG
    HELPER --> AGG
    TCCU --> DB
    HELPER --> DB
    AGG --> DB
    AGG --> UI
    DB --> UI
```

---

## 🚀 快速开始（无需安装完整版 Xcode）

本项目基于标准 **Swift Package Manager** 构建，仅需安装 **macOS Command Line Tools**（`xcode-select --install`）即可直接编译并打包为签名 `.app`：

```bash
# 1. 运行核心引擎自测套件
swift run NoSnitchSelfTest

# 2. 编译原生 arm64 Release 版本并打包为 No Snitch.app
chmod +x scripts/build_app.sh
./scripts/build_app.sh

# 3. 启动应用（也可将 dist/No Snitch.app 拖入 /Applications）
open "dist/No Snitch.app"
```

---

## 🔧 首次配置指南

1. **授予完全磁盘访问权限 (FDA)**  
   点击菜单栏顶部 **No Snitch** 盾牌图标 → **打开完整审计面板** → **规则与系统设置** → 点击「完全磁盘访问权限」右侧的 **打开系统设置**，将 `No Snitch.app` 加入列表后点击 **重新检测**。
2. **（可选）启用系统级 TCC 后台助手**  
   如需同时审计系统级 `TCC.db`（录屏、完全磁盘访问、辅助功能、输入监控），在「规则与系统设置」中点击 **一键安装助手**，并在系统「完全磁盘访问权限」中添加 `/Library/PrivilegedHelperTools/NoSnitchHelper`。随时可一键彻底卸载。

---

## 📁 目录结构

```text
NoSnitch/
├── Package.swift                       # Swift 6 Package 定义
├── Resources/
│   └── AppIcon.icns                    # 专属深空琉璃护盾多分辨率图标
├── scripts/
│   ├── generate_icon.swift             # CoreGraphics + ImageIO 矢量图标生成脚本
│   └── build_app.sh                    # 原生 arm64 Release 编译与 .app 打包签名脚本
└── Sources/
    ├── NoSnitchCore/                   # 核心库：数据模型、SQLite WAL、采集器、会话聚合、IPC、导出
    ├── NoSnitch/                       # SwiftUI Liquid Glass 菜单栏应用与四视图审计窗口
    ├── NoSnitchHelper/                 # 可选单向只读 LaunchDaemon 特权助手
    └── NoSnitchSelfTest/               # 零外部依赖核心自测套件
```

---

## 🤝 Contributors & Co-Authors

- **[@darlingh11235](https://github.com/darlingh11235)** — Creator & Product Design
- **Antigravity** — Co-Author & Engineering Partner

---

## 📄 License

本项目基于 [MIT License](LICENSE) 开源。所有审计数据 100% 存储于本机 SQLite 数据库，绝无任何遥测或网络上传。

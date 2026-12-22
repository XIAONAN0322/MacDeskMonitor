# 本机监控 · MacDeskMonitor

在 Mac 桌面看 CPU 曲线、内存压力和热状态。点击卡片可查看占用最高的 15 个进程，按应用汇总，或勾选应用并确认正常退出。

| 横版 · 244 × 116 点 | 窄版 · 136 × 154 点 |
|:---:|:---:|
| ![横版卡片](横版预览.png) | ![窄版卡片](监控实测.png) |

**1.5.1 版适用于 Apple Silicon（M 系列芯片）及 macOS 14 或更高版本。** 应用使用 Swift、AppKit 和 SwiftUI。所有指标都在本机采集，离线可用，无需登录、Node.js 或其他电脑。

## 交给 Codex 安装

将下面这段发给朋友 Mac 上的 Codex，或直接让它按本页安装。

> 请帮我在这台 Mac 上安装并启动 https://github.com/XIAONAN0322/MacDeskMonitor 。先检查系统兼容性和安装脚本，下载完整源码，解压后在项目根目录运行 `bash install.sh`。完成后核实进程和桌面卡片。遇到已有版本先停止，不要覆盖，不要修改系统安全设置或启用登录自启。

## 自己安装

1. [下载完整项目 ZIP](https://github.com/XIAONAN0322/MacDeskMonitor/archive/refs/heads/main.zip)，解压后在终端进入含有 `install.sh` 的文件夹。
2. 执行 `bash install.sh`。有 Apple Swift 命令行工具时自动运行测试并本机编译。没有工具时校验随附的应用包并安装。
3. 应用放在 `~/Applications/本机监控.app`，启动后查看桌面左上角或菜单栏心电图图标。不会自动开启登录启动。

脚本无需管理员权限，不联网，不覆盖同名应用。只安装不启动可用 `bash install.sh --no-open`。已有同名应用时，先退出并把旧版移至别处，再重新安装。

**仅下载应用**　[Apple Silicon 应用压缩包](https://github.com/XIAONAN0322/MacDeskMonitor/raw/refs/heads/main/MacDeskMonitor-1.5.1-arm64.zip) · [SHA-256 校验值](SHA256SUMS)

应用使用本地签名，未经 Apple 公证。macOS 可能拦截从网上下载的预编译版本。可使用 Apple 命令行工具在完整项目目录运行 `bash install.sh --source` 本机编译。如果同名应用已安装，请先移走旧版。无需关闭安全检查。

## 使用

- 点 CPU 查看进程排行。整机满载为 100%，10 核机型的一个核心满载约占 10%。
- 点内存查看各项用量和百分比。判断是否需要关闭应用时，先看内存压力。
- 开启「只看应用」合并可识别的辅助进程。可选多个应用并确认正常退出。请先保存工作，带锁项目只读。
- 拖动卡片调整位置，右键切换布局、置顶和刷新间隔。若需要自启，可在菜单里勾选「登录时启动」。
- 卸载时先取消「登录时启动」，退出本机监控，再移走应用。[使用说明](使用说明.md)

## 开发与许可

单独测试可运行 `bash test.sh`。要编译到指定的空闲路径，可运行 `bash build.sh "$HOME/Desktop/本机监控.app"`。源码包内的脚本使用 bash 调用，无需修改文件权限。

[GPL-3.0 许可](LICENSE) · [图标和字体来源及声明](NOTICE.md)

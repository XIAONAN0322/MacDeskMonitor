![MacDeskMonitor 本机监控，CPU、内存、网速与功耗双页预览，图中为示例数据](Cover.png)

# 本机监控 · MacDeskMonitor

**[下载最新版 MacDeskMonitor.zip ↓](https://github.com/XIAONAN0322/MacDeskMonitor/releases/latest/download/MacDeskMonitor.zip)**　·　[版本与校验值](https://github.com/XIAONAN0322/MacDeskMonitor/releases/latest)　·　[更新日志](CHANGELOG.md)　·　[使用说明](使用说明.md)

适用于 **Apple Silicon Mac，macOS 14 及以上**。一张可以拖动的桌面卡片，提供 10 套风格、两种布局和深浅外观。原生 Swift 应用，监控功能离线可用，无需登录或安装 Node.js。

## 初次安装和升级

**新老用户下载同一个包。旧版可以保持运行，无需卸载。**

1. 点上方「下载最新版」，完整解压 `MacDeskMonitor.zip`。请保留文件夹里的配套文件。
2. 双击 **安装或升级.command**。也可以在解压目录运行 `bash install.sh --update`。
3. 看到桌面卡片后，右键看顶部版本号。找不到卡片时，点菜单栏的心电图图标，选择「显示在最前 12 秒」。

| 这台 Mac 上的情况 | 安装器会做什么 |
| --- | --- |
| 没装过 | 安装到 `~/Applications/本机监控.app` 并启动，默认不开启登录启动 |
| 标准位置有旧版 | 先校验新版，再退出并备份旧版，替换后重新启动。保留偏好、位置和登录项 |
| 已经是同版 | 跳过重复安装，必要时启动卡片 |
| 版本更高、路径冲突或校验失败 | 停止并提示原因，避免降级或覆盖不明应用 |

**以后更新**　右键卡片 →「获取最新版本」→ 在发布页的 Assets 中选择 **MacDeskMonitor.zip**。旧版没有这个菜单时，直接点本页上方的下载链接。菜单只在点击时打开浏览器，不会后台查更新。

**撤销升级**　安装后的启动检查失败时，脚本会尝试恢复旧版。想主动回退，请保留升级包，运行其中的「文件/撤销升级.command」并按提示确认。回退会沿用当前偏好。

## 交给 Codex 安装或升级

将下面整段复制给 Mac 上的 Codex 即可。

> 请在这台 Mac 上安装或升级本机监控，仓库为 https://github.com/XIAONAN0322/MacDeskMonitor 。先检查 Apple Silicon、macOS 14 或更高版本和现有安装位置。查看该仓库的最新正式 Release，从 https://github.com/XIAONAN0322/MacDeskMonitor/releases/latest/download/MacDeskMonitor.zip 下载统一安装包，核对发布说明里的 SHA-256 与版本，完整解压并检查脚本。在 install.sh 所在目录运行 bash install.sh --update。首次安装不要开启登录自启，旧版不要手动卸载，保留布局、风格、位置、刷新间隔和登录项。同版无需重装，遇到更高版本、非标准路径、重名或校验失败时停止并告诉我原因。不要使用 sudo 或关闭系统安全检查。完成后核对正式版版本、应用签名、单个运行进程及卡片可见性，并报告结果。

## 卡片怎么用

- **左右翻页**　双指左右滑动，或点「…」旁的页码箭头。上下滚动切换风格，右键选择布局和刷新间隔。
- **CPU 与内存**　点读数查看前 15 项，支持按应用汇总、展开和确认退出。带锁项目只读。CPU 按整机计算，10 核机器的一个核心满载约占 10%。目前仅基础款 M5 在测点有效时显示摄氏度，其他机型保留系统热状态。
- **网速与电池**　点下载区看双向流量，点功率区看整机估计功耗、电池充放电和可用的时间估计。传感器缺失时会降级显示。
- **持续高占用提醒**　每约 10 秒检查一次可读进程。单个进程连续 3 分钟每段平均都超过整机 CPU 的 20% 时提示。可忽略或关闭，不会自动结束应用。

![十套横版的 CPU 和内存页，使用示例数据](Styles-Wide.png)

[首页窄版](Styles-Compact.png)　·　[网速与电池横版](Network-Wide.png)　·　[网速与电池窄版](Network-Compact.png)

## 系统提示与源码

应用为本地签名，未经 Apple 公证。若 macOS 拦截，请核实下载来源。已安装 Apple Swift 命令行工具的用户可检查脚本后在完整安装包目录运行 `bash install.sh --update --source`，由本机测试并编译。请保留系统安全设置。GitHub 自动生成的 Source code 压缩包主要用于开发。

项目根目录支持 `bash test.sh` 和 `bash build.sh "$HOME/Desktop/本机监控.app"`，构建目标须为空。原生应用安装后，历史采样只保存在内存，重启后重新积累。需要登录自启可在菜单勾选。卸载前先取消登录自启并退出，再移走应用。

[GPL-3.0 许可](LICENSE)　·　[资源与声明](NOTICE.md)

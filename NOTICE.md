# MacDeskMonitor · 本机监控

本仓库的程序源码以 [GNU General Public License v3.0](LICENSE)（SPDX 标识 GPL-3.0-only）发布。此软件按现状提供，无任何担保。安装包附有源码及独立构建脚本 build.sh。

1.13 起使用为本项目新设计的应用图标。正式安装包支持保留设置升级与回退。基础款 M5 的测点标识参考 [Stats 的实机测量记录](https://github.com/exelban/stats/pull/3027)，并在本机逐项验证。风格对比图中的读数是示例。

## 传感器资料

温度读取仅使用按机型筛选的硬件标识。候选测点参考 [Stats 传感器表](https://github.com/exelban/stats/blob/a7891516ee79202e9d9fe22abf45061e6212ebb8/Modules/Sensors/values.swift) 和 [iSMC 的测点记录](https://github.com/dkorunic/iSMC/blob/master/smc/sensors.go)。整机功率备用读数参考 [PSTR 硬件记录](https://github.com/sebhildebrandt/macos-smc/blob/main/docs/smc-keys.md)。这些是社区整理的传感器标识，系统版本和机型可能影响可用性。应用不会写入控制器或修改风扇。

## 第三方资源

- 旧版图标来自 [Node Console](https://github.com/2993845045zhy/node-console) 的 macOS 应用图标集，保留原有许可声明。[上游 GPL-3.0 许可](Resources/Node-LICENSE)。
- Node Console 对部分图标等素材注明了 Strata 来源，版权归 2026 Niko1221 和 Strata 贡献者所有。保留其 [MIT 声明](Resources/Strata-MIT.txt)。
- 数字字体 NodeOutfit-Black.ttf 沿用 Node Console 中的 Outfit 版本，版权归 2021 The Outfit Project Authors 所有。[字体项目](https://github.com/Outfitio/Outfit-Fonts) · [SIL Open Font License 1.1](Resources/OFL.txt)。

应用中的许可文件随应用存放在 Contents/Resources 下。所有第三方资源保留各自的许可和声明。

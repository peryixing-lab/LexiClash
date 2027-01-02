<p align="center">
  <img src="./docs/banner.png" alt="LexiClash 跃萤" width="100%" />
</p>

<h1 align="center">跃萤 · LexiClash</h1>

<p align="center">
  <strong>HarmonyOS 7+ 原生代理客户端 · ArkTS / ArkUI + C++ N-API + Go (mihomo) 内核</strong>
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="./README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/peryixing-lab/LexiClash/releases/latest"><img src="https://img.shields.io/github/v/release/peryixing-lab/LexiClash?style=flat-square&label=Release&color=4F46E5" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/HarmonyOS-7%2B%20API%2026%20%C2%B7%20arm64-111111?style=flat-square" alt="HarmonyOS 7+ API 26" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg?style=flat-square" alt="GPL-3.0 License" /></a>
</p>

<p align="center">
  <a href="https://appgallery.huawei.com/apptest/eWk8pOcovd"><strong>加入邀请测试</strong></a> ·
  <a href="#界面预览">界面预览</a> ·
  <a href="#这个应用能帮你搞定什么">核心功能</a> ·
  <a href="#安装与使用">安装与使用</a> ·
  <a href="#从源码构建与运行">源码构建</a> ·
  <a href="#项目结构">项目结构</a> ·
  <a href="#开源协议与致谢">开源协议</a>
</p>

---

> 面向 **HarmonyOS 7 及以上版本**的原生代理客户端——用 ArkTS / ArkUI 写界面、靠 C++ / N-API 桥接 Go（mihomo）代理内核，不套壳、无广告、配置完全掌控在自己手里。

在纯血鸿蒙上折腾代理工具时，常常会在这些地方卡住：

- 跨平台套壳方案依赖重、手势与系统设置页割裂，原生 VPN / TUN 权限与后台任务协调很容易掉链子；
- 想同时用上订阅更新、链式代理、真实并发延迟测试，或者针对部分应用做白名单 / 黑名单分流，经常缺少成体系的配置与可视化入口；
- 需要手动检查规则分流、DNS 查询、活跃连接和日志，或者防范 WebRTC / STUN 与双栈 IPv6 泄漏，却找不到透明可核对的工具页；
- 自己从源码打包又担心 Go 内核交叉编译太折腾，缺签名配置也不知从哪下手。

**`跃萤（LexiClash）`** 基于前序项目 [OHClash](https://github.com/peryixing-lab/OHClash) 持续演进而来，参考并适配了 [FlClash](https://github.com/chen08209/FlClash) 的 Go 内核封装与 [ClashMeta（mihomo）](https://github.com/MetaCubeX/mihomo) 分支源码，为鸿蒙设备提供原生界面与系统级 TUN 接管体验。

> **测试与免责说明**：鸿蒙版已通过「跃萤」马甲在除中国大陆之外的地区上架，中国大陆开启应用市场邀请测试（[在华为应用市场打开测试邀请](https://appgallery.huawei.com/apptest/eWk8pOcovd)），支持 `ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO` 权限保活。**本软件仅供参考与学习**，采用 [GNU GPL v3.0](LICENSE) 开源协议，不提供任何形式的担保；项目**不提供任何代理节点或订阅服务**，使用者需自行准备配置。

---

## 界面预览

依次为仪表盘、代理、配置与工具页面（截图展示尚未添加配置时的默认状态）：

<p align="center">
  <img src="docs/screenshots/dashboard.png" width="24%" alt="仪表盘" />
  <img src="docs/screenshots/proxies.png" width="24%" alt="代理页面" />
  <img src="docs/screenshots/profiles.png" width="24%" alt="配置页面" />
  <img src="docs/screenshots/tools.png" width="24%" alt="工具页面" />
</p>

---

## 这个应用能帮你搞定什么？

**当前源码新增** [批量添加订阅、配置切换、节点选择检查、历史版本和备份恢复](docs/profile-workflows.md)，以及 [仪表盘节点快切、用量统计、跨组查找与网络诊断](docs/network-diagnostics.md)。已发布的 HAP 可能尚未包含这些更改。

- **仪表盘与多端自适应布局**：集中呈现实时运行状态、网速流量、订阅余量/到期提醒与局域网代理共享二维码；一键切换规则（Rule）/ 全局（Global）/ 直连（Direct）模式；平板（2 列）与 2in1 PC（3 列）采用高度均衡 Bento 卡片排版，支持侧边栏常驻网速开关与键盘快捷键（`Ctrl/Cmd+K/T/1-4`）。
- **鸿蒙桌面服务卡片与快捷方式**：内置 `2×2` 快捷开关与 `2×4` 控制台桌面服务卡片及长按应用图标快捷方式，无需进入 App 即可高频操作。
- **完整配置管理与多渠道导入**：支持 `clash://` DeepLink 外部唤起、Scan Kit 相机扫码与相册识图、`DocumentViewPicker` 本地文件选取、窗口拖拽 `.yaml` 导入、代理/直连双通道订阅拉取与 12h/24h/72h 自动静默更新。
- **本地加密备份恢复与 WebDAV 云同步**：支持明文 JSON 或 **PBKDF2-SHA256 + AES-256-GCM** 口令加密导出导入，以及基于 `RemoteCommunicationKit` 的 WebDAV 云端同步。
- **代理组与节点进阶调度**：支持代理分组浏览、一键选最快、收藏置顶、协议/地区筛选、节点详情查看、16 并发快速延迟测试与大列表 `LazyForEach` 虚拟化滚动。
- **本地节点分组**支持按批次指定手动策略组。订阅改组时先预览受影响的节点，逐组选择去向并确认。后续更新沿用所选组。
- **链式代理**支持为每份配置保存多套方案、调整节点顺序、修复缺失的节点和策略组。可先核对草稿与当前路径，预览后再应用。更新失败时自动回滚并支持重试。
- **鸿蒙原生 VPN Extension 与三级后台保活**：系统 VPN 连接始终启用 TUN，支持 System / gVisor / Mixed 协议栈、MTU 调节与应用后重连，结合 `specialScenarioProcessing` / `taskKeeping` / `dataTransfer` 三级保活策略提升连接稳定性（详见 [TUN 使用说明](docs/tun.md)）。
- **按包名分应用代理**：内置常用鸿蒙应用包名预设库，支持从截图/剪贴板自动提取包名与批量导入导出（详见 [分应用代理说明](docs/app-routing.md)）。
- **防泄露隐私保护**：覆盖 WebRTC / STUN 防泄露、双栈 TUN 接管、代理 DNS 与 UDP 失败阻断（行为细节与真机验收步骤见 [网络隐私说明](docs/privacy.md)）。
- **免 Key 六维 IP 纯净度检测**：参考 [IPQuality](https://github.com/peryixing-lab/IPQuality) 与 [MyIP](https://github.com/peryixing-lab/MyIP) 实现，集成多栈分流出口对照、Scamalytics / ipquery.io / proxycheck.io / IPPure 等多数据库风险因子交叉核验、IANA RDAP / `ip.guide` 原生与广播 IP 鉴定、11 项流媒体与 AI 解锁探测、多源 DNS 泄漏检测、14 个实时 DNSBL 黑名单与 SMTP 25 / 587 邮局连通性探测，支持一键打码导出 Markdown 报告（**检测结果仅供参考**）。
- **全套可视化排障与外观定制**：内置真实 `/dns/query` 诊断、连接/请求一键加覆写规则、规则总览与域名/IP 匹配测试、外部资源校验在线更新、一键复制脱敏诊断报告以及主题与外观调节。

> 当前处于持续迭代阶段，不同机型、协议与网络环境的稳定性仍需更多真机验证；完整版本记录见 [CHANGELOG.md](CHANGELOG.md)。

---

## 安装与使用

### 1. 下载 Release（未签名 HAP）

前往 [GitHub Releases](https://github.com/peryixing-lab/LexiClash/releases) 获取发布包：

- `v1.3.1` 提供 **ARM64 未签名 HAP** 与 `SHA256SUMS.txt`。
- 未签名 HAP 需使用你自己的华为开发者证书与设备调试 Profile 签名后方可安装，或直接按下方步骤从源码构建运行。仓库与 Release 均不随包提供个人签名证书、密钥或调试配置。

### 2. 分应用代理快速取包名技巧

在「工具 → 分应用代理」填写并勾选应用包名即可控制分流范围：选择**白名单**时仅勾选应用进入 VPN，选择**黑名单**时勾选应用直连、其余应用走 VPN。连接状态下点击「应用并重连」即刻生效。

1. 打开目标应用并切到正常功能页（避开桌面、系统弹窗或最近任务视图），截取一张屏幕截图；
2. 在系统图库详情或文件管理器中查看该截图的完整文件名；
3. **截图文件名的最后一段即应用包名**（去掉 `.png` / `.jpg` 等扩展名，例如以 `_com.example.app.png` 结尾则包名为 `com.example.app`）；
4. 填入「应用包名」列表并勾选保存即可（更多限制与用法见 [分应用代理说明](docs/app-routing.md)）。

<details open>
<summary><code>v1.6.0</code> 版本更新记录（当前源码版本）</summary>

- **Apple HIG 视觉与沉浸光感全面打磨**：重构首页、代理、配置、工具及平板/2in1 工作区的统一视觉与过渡动效，去除悬浮底栏底部色块，重做极简自适应启动页；修复 `GRADUAL_BLUR` 标题栏模糊触发过迟问题（对齐 `0vp → 8vp` 并消除纵向 `contentStartOffset` 负偏移死区）；代理设置改为右上角毛玻璃弹窗，链式代理升级为内联方案编排；
- **VPN 重开连接提速与分应用代理扩容**：GeoData 校验改用分块读取与缓存并延迟至首帧后，缩短 VPN 恢复与僵尸会话探测耗时；分应用代理预设扩展至 71 个常见鸿蒙应用，支持关键词搜索与一键批量勾选；
- **仪表盘、订阅管理与诊断闭环升级**：新增仪表盘「节点快切」、今日/7 日流量用量与月度提醒；新增内置 YAML 编辑器、配置级覆写规则、订阅更新变更预览与批量导入/更新、恢复前备份比对，以及增强版连接/规则/DNS/日志/提供方诊断（详见 [CHANGELOG.md](CHANGELOG.md)）；
- 将应用版本号升级至 `1.6.0`。

</details>

<details>
<summary>展开查看：<code>v1.5.0</code> 版本更新记录</summary>

- 新增免 Key 六维 **IP 纯净度检测** 工作台（参考 [IPQuality](https://github.com/peryixing-lab/IPQuality) 与 [MyIP](https://github.com/peryixing-lab/MyIP)），涵盖多源风险因子交叉核验、原生/广播 IP 鉴定、11 项流媒体与 AI 解锁、DNS 泄漏探测、实时 DNSBL 黑名单与 SMTP 25 / 587 邮局连通性检测；
- 新增 IP 检测「仅供参考」声明（页面底部与导出 Markdown 报告均含说明），优化检测超时容错、握手后 TTFB 延迟采集与结果排版；
- 将应用版本号升级至 `1.5.0`。

</details>

<details>
<summary>展开查看：<code>v1.3.1</code> 版本更新记录</summary>

- 修复了一些已知问题。

</details>

<details>
<summary>展开查看：<code>v1.3.0</code> 版本更新记录</summary>

- **导入闭环与云同步**：支持 `clash://` DeepLink、Scan Kit 扫码/相册识图、`DocumentViewPicker` 本地文件选取与窗口拖拽导入；新增明文 / AES-256-GCM 加密本地备份恢复与真实 WebDAV 云同步；
- **订阅双通道与自动刷新**：支持自动双通道（直连失败自动回退本地代理）、12h/24h/72h 静默自动更新，以及首页流量余量/到期提醒徽标；
- **鸿蒙桌面服务卡片与快捷方式**：新增 `2×2` / `2×4` 桌面服务卡片与图标长按快捷方式；
- **分应用与诊断闭环**：内置常用鸿蒙包名预设库与截图/剪贴板提取包名；新增 mihomo `/dns/query` 诊断、连接/请求一键加规则、规则总览与域名/IP 匹配测试、外部资源校验在线更新及脱敏诊断报告导出；
- **节点进阶与性能重构**：新增分组一键选最快、收藏置顶、协议/地区筛选与节点详情；拆分高频实时流通道、移除首页 `ForEach` 重建并将大列表迁至 `LazyForEach`；
- **平板 / 2in1 体验与工程打磨**：新增高度均衡 Bento 多列仪表盘、侧边栏网速与一键开关、硬件快捷键（`Ctrl/Cmd+K/T/1-4`）与局域网共享二维码；启用 Release ArkGuard 混淆白名单校验与 CSPRNG Token（详见 [CHANGELOG.md](CHANGELOG.md)）。

</details>

<details>
<summary>展开查看：<code>v1.0.1</code> 版本更新记录</summary>

- 新增分应用代理：支持白名单、黑名单、按包名管理应用及本地持久化保存；
- 系统 VPN 连接默认且始终使用 TUN：移除冗余独立开关，保留协议栈与 MTU 设置；
- 优化启动与连接链路：减少重复检查等待，通知初始化不再阻塞连接成功状态；
- 修复连接中切换链式代理节点的问题：更新失败自动恢复原配置并支持直接重试；
- 完善 IPv4 / IPv6、代理 DNS、WebRTC / STUN 防泄露策略及配套文档说明。

</details>

---

## 从源码构建与运行

### 1. 克隆仓库

```sh
git clone https://github.com/peryixing-lab/LexiClash.git yueying
cd yueying
```

仓库已包含完整 Go 内核封装、mihomo 分支源码以及预编译 ARM64 原生库（`entry/libs/arm64-v8a/libflclash_core.so`）与头文件（`entry/src/main/cpp/prebuilt/arm64-v8a/flclash_core.h`），**常规克隆后无需再初始化子模块或单独安装 Go**。产物来源、SHA-256 与自编译说明见 [native/PREBUILT.md](native/PREBUILT.md) 与 [Go 内核构建说明](docs/build-native.md)。

### 2. 开发环境要求

- **DevEco Studio**：**不低于 `26.0.0 Release`**（[华为官方下载入口](https://developer.huawei.com/consumer/cn/download/) · [官方安装说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/ide-software-install) · [26.0.0 Release 说明](https://developer.huawei.com/consumer/en/doc/doccenter-release-notes/deveco-studio-new-features-2600/)）；
- **开发者账号与 SDK**：在 [华为开发者联盟](https://developer.huawei.com/consumer/cn/) 完成注册与实名认证，安装 **HarmonyOS SDK `26.0.0`** 及 Native 工具链（目标与最低兼容 SDK 均为 `26.0.0`，原生架构为 `arm64-v8a`）；
- **运行设备**：系统 **不低于 HarmonyOS 7** 的 ARM64 真机。

<details>
<summary>展开查看：DevEco Studio 签名配置与真机运行步骤</summary>

1. 使用 DevEco Studio 打开仓库根目录，等待工程同步与依赖安装完成；
2. 点击 **文件 → 项目结构 → 签名配置 → 自动生成签名文件**（英文界面：**File → Project Structure → Signing Configs → Automatically generate signing**），登录开发者账号生成本机调试签名；
3. 在鸿蒙设备上打开 **开发者模式** 与 **USB 调试**，用数据线连接电脑并在设备端允许调试授权；
4. 选择已连接的设备后点击 **运行（Run）**，等待编译、签名与安装启动，进入应用后导入个人订阅或节点配置并完成系统 VPN 授权即可。

> 提交代码前请务必移除 `build-profile.json5` 中自动写入的 `signingConfigs` 及本机路径，切勿将证书、密钥或口令提交到 Git。

</details>

---

## 项目结构

| 路径 | 作用 |
| :--- | :--- |
| [`entry/src/main/ets/`](entry/src/main/ets/) | ArkUI 页面、配置管理、内核控制与 VPN 生命周期管理 |
| [`entry/src/main/cpp/`](entry/src/main/cpp/) | C++ / N-API 原生桥接层及预编译头文件（`prebuilt/arm64-v8a/flclash_core.h`） |
| [`entry/libs/arm64-v8a/`](entry/libs/arm64-v8a/) | 随仓提供的 ARM64 原生内核动态库（`libflclash_core.so`） |
| [`native/core/`](native/core/) | Go 内核封装、OpenHarmony 适配与 `Clash.Meta/` 分支源码 |
| [`native/build-core.sh`](native/build-core.sh) | ARM64 原生内核构建脚本（构建说明见 [native/PREBUILT.md](native/PREBUILT.md)） |
| [`docs/`](docs/) | 协议与隐私专题文档（`tun.md`、`app-routing.md`、`privacy.md`、`build-native.md`）与 `screenshots/` |
| [`scripts/`](scripts/) | 本地验证与图标生成辅助脚本 |

---

## 开源协议与致谢

- 本项目采用 **GNU General Public License v3.0（GPL-3.0）** 开源，完整条款见 [LICENSE](LICENSE)。参考学习的提示不构成额外许可限制；任何复制、修改或分发须遵循 GPL-3.0 与所引用组件的许可证。
- **[OHClash](https://github.com/peryixing-lab/OHClash)**：由我开发的前序项目，跃萤在其基础上演进迭代。
- **[FlClash](https://github.com/chen08209/FlClash)**：参考产品交互设计，并使用、适配其 Go 内核封装。
- **[ClashMeta / mihomo](https://github.com/MetaCubeX/mihomo)** 与 **[FlClash 的 Clash.Meta 分支](https://github.com/chen08209/Clash.Meta)**：提供核心代理引擎与适配基础。
- **[IPQuality](https://github.com/peryixing-lab/IPQuality)**：参考其 IP 纯净度与质量体检维度设计（多数据库风险因子矩阵、Scamalytics 欺诈分、原生/广播 IP 鉴定、流媒体与 AI 解锁、实时 DNSBL 黑名单及 SMTP 25 / 587 邮局连通性）。
- **[MyIP](https://github.com/peryixing-lab/MyIP)**：参考其多栈分流出口对照、DNS 泄漏探测及 IP 信息展示体验。
- **[OpenHarmony Go](https://gitcode.com/openharmony-sig/ohos_golang_go)**：OpenHarmony 平台 Go 工具链支持。

> **IP 检测声明**：应用内 IP 纯净度检测功能由本机直接访问公开第三方免 Key 数据源（如 `ip-api`、`Scamalytics`、`ipquery.io`、`proxycheck.io`、`IPPure`、`ipwho.is`、`IP.SB`、`IANA RDAP`、`ip.guide`、`ipleak.net` 等），**所有检测结果仅供参考，不构成绝对准确性保证**。

完整的第三方来源、版本与许可声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，原作者版权信息均保留在对应源码目录中。

> 如果大家对 **Android、Windows 或 macOS** 版本有较多需求，欢迎在 [Issues](https://github.com/peryixing-lab/LexiClash/issues) 提交反馈。

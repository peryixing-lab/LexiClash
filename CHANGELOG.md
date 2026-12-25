# 更新日志（Changelog）

本文件记录 **跃萤（Yueying）** 的主要版本变更，目标兼容基线为 **HarmonyOS API 26.0.0（ARM64）**。

## [1.5.0-beta] - 2026-12-25

- 解决工具-常规设置内无法操作和切换的问题（感谢 daoshikai 提供的 issue#1）。
- 优化界面。
- 添加 IP 纯净度检测（实验，检测结果仅供参考）。

## [1.3.1] - 2026-12-18

- 修复了一些已知问题。

## [1.3.0] - 2026-12-12

### 新增（Added）
- **订阅与节点导入闭环（DeepLink + 扫码 + 本地文件）**：
  - 在 `module.json5` 注册 `clash://`、`flclash://`、`clashmeta://`、`yueying://` 协议与本地文本配置关联，`EntryAbility` 冷/热启动接管浏览器「一键导入」与文件管理器打开。
  - 接入鸿蒙原生 Scan Kit（`@kit.ScanKit`），支持相机扫码及相册识图导入订阅链接、单节点分享链接（`vless://`、`hy2://`、`ss://` 等）与 YAML 配置。
  - 配置页支持 `DocumentViewPicker` 一键选取本地 `.yaml` / `.yml` / `.txt` 文件导入。
- **本地加密备份恢复与 WebDAV 云同步**：
  - 新增 `BackupSyncService`，支持通过 `DocumentViewPicker` 导出/导入完整配置快照（订阅、覆写规则、收藏、分应用名单、TUN/DNS 策略与外观），支持明文 JSON 或 **PBKDF2-SHA256 + AES-256-GCM** 口令加密导出/解密恢复（导出文件不包含 WebDAV 密码）。
  - 基于 `@kit.RemoteCommunicationKit`（`rcp`）实现真实 WebDAV `PROPFIND` / `MKCOL` / `PUT` / `GET` 连接测试、目录初始化、云端上传、备份列表与一键恢复（支持走当前代理同步）。
- **订阅自动更新与代理/直连双通道拉取**：
  - 每个 URL 订阅支持独立设置更新通道（自动双通道：直连失败自动切本地代理 / 仅直连 / 仅走代理）与静默自动更新周期（关闭 / 12h / 24h / 72h）。
  - 首页配置卡片新增温和的流量余量不足（剩余 ≤ 15%）与即将到期/已过期提醒徽标。
- **鸿蒙桌面服务卡片与快捷方式**：
  - 新增 `FormExtensionAbility`（`EntryFormAbility`）与 `2×2`（快捷开关）/`2×4`（控制台）桌面服务卡片，支持展示连接状态、当前节点、累计流量，以及一键切换连接与规则/全局/直连模式。
  - 新增桌面图标长按快捷方式（「切换 VPN 连接」「快速节点测速」「DNS 诊断查询」）。
- **分应用代理体验升级**：
  - 内置常用鸿蒙应用包名预设库（按社交、金融、影音、系统等分类），支持一键勾选加入白名单/黑名单。
  - 支持从图库截图文件名与剪贴板自动识别提取应用包名，并支持名单批量导入/导出。
- **可视化网络诊断与规则能力**：
  - 「DNS 查询」接入 mihomo 真实 `/dns/query` 诊断探针，实时展示解析结果、TTL 与耗时。
  - 「实时连接」与「请求记录」支持点击域名一键添加覆写规则（直连 / 当前节点 / 拒绝）并热生效。
  - 「日志」页支持一键生成并复制脱敏诊断报告（自动过滤 URL、分享链接、Bearer Token 与密码凭据）。
  - 新增「规则总览与域名/IP 匹配测试」页面，支持拉取内核实时 `/rules` 与命中计数，并可离线模拟测试 `DOMAIN` / `DOMAIN-SUFFIX` / `DOMAIN-KEYWORD` / `DOMAIN-REGEX` / `IP-CIDR` / `MATCH` 命中结果。
- **节点管理进阶与外部资源校验更新**：
  - 代理页面新增分组内「一键选最快」、节点收藏置顶、协议/地区/仅收藏筛选 Chips，以及节点详情底部弹窗（协议、可复制地址、地区、UDP 状态、延迟与快捷操作）。
  - 「外部资源」页展示本地 `geoip.metadb` / `geosite.dat` 完整性状态与实时 Proxy/Rule Providers 信息，支持走代理一键在线更新并在替换前做结构完整性校验（失败自动保留原库）。
- **平板 / 鸿蒙 PC（2in1）效率与布局增强**：
  - 仪表盘引入高度均衡的 Bento 分栏算法（平板 2 列 / 2in1 3 列），收紧桌面端卡片圆角（`22vp` / 内块 `14vp`）与 `16vp` 网格间距，并将顶部「仪表盘」标题栏与卡片网格左右对齐，消除大屏列高失衡与底部留白。
  - 侧边导航栏常驻实时上下行网速与一键连接开关。
  - 支持全局硬件键盘快捷键：`Ctrl/Cmd + K`（搜索节点）、`Ctrl/Cmd + T`（当前分组测速）、`Ctrl/Cmd + 1~4`（切换主页面）。
  - 内网 IP 卡片新增局域网代理共享二维码（`QRCode`）；配置页支持窗口拖拽纯文本或 `.yaml`/`.yml` 文件直接导入。

### 优化与安全（Changed & Security）
- **前台流畅度与耗电治理**：
  - 拆分 `AppStateStore` 高频实时流（网速/流量/运行时长/活跃连接/内存）与低频配置状态订阅通道，消除 `Index.ets` 与 `DashboardComponents.ets` 中 `ForEach` key 绑定 `revisionTick` 导致的每秒卡片销毁重建。
  - 代理页面 Tab 节点网格与实时连接/请求记录/日志/规则总览迁移至 `LazyForEach` + 虚拟化容器与 `cachedCount`，大订阅滚动更顺滑。
- **版本号与多语言资源**：版本号统一升级至 `1.3.0`（`versionCode: 1000003`），关于页与诊断报告改为通过 `bundleManager.getBundleInfoForSelf` 动态读取版本号；补齐 `en/element/string.json` 与 `base/element/string.json` 键一致性。
- **Release 混淆与工程安全**：
  - 启用 Release 模式 ArkGuard 混淆，并配置覆盖持久化 JSON、VPN 跨进程 IPC、桌面卡片、N-API 桥接、mihomo REST 与 `hiAppEvent` 字段的 `-keep` 白名单。
  - 本地控制器 Bearer `secret` 升级为 `@kit.CryptoArchitectureKit` CSPRNG 生成。
  - 首页底部 `dockMaterial` 增加设备能力检测惰性防护；统一 `EntryAbility` / `EntryBackupAbility` 日志标签；同步更新 `docs/tun.md` 三层保活文档并清理仓库临时杂项文件。

### 已知说明（Notes）
- 不同设备、协议与网络环境下的真机表现仍需持续验证；正式发布签名时请妥善归档 `entry/build/default/cache/default/default@CompileArkTS/esmodule/release/obfuscation/nameCache.json`。

---

## [1.0.1]

- 新增分应用代理，支持白名单、黑名单、按包名管理应用和本地保存。
- 系统 VPN 连接始终使用 TUN，移除独立开关，保留协议栈与 MTU 设置。
- 减少启动时的重复检查与等待，通知初始化不再阻塞连接成功状态。
- 修复连接中更换链式代理节点的问题，更新失败时恢复原配置，支持直接重试。
- 完善 IPv4/IPv6、代理 DNS、WebRTC/STUN 防泄露策略及相关说明。

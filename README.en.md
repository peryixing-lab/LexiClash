<p align="center">
  <img src="./docs/banner.png" alt="LexiClash" width="100%" />
</p>

<h1 align="center">LexiClash (跃萤)</h1>

<p align="center">
  <strong>HarmonyOS 7+ Native Proxy Client · ArkTS / ArkUI + C++ N-API + Go (mihomo) Core</strong>
</p>

<p align="center">
  <a href="./README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <a href="https://appgallery.huawei.com/link/invite-test-wap?taskId=5c5ebbec01fb416dd46f188d5ba1aac5&invitationCode=1A8x50GW2nI"><img src="https://img.shields.io/badge/AppGallery-Invite%20Beta-7C3AED?style=flat-square" alt="AppGallery Invite Beta" /></a>
  <a href="https://github.com/peryixing-lab/LexiClash/releases/latest"><img src="https://img.shields.io/github/v/release/peryixing-lab/LexiClash?style=flat-square&label=Release&color=4F46E5" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/HarmonyOS-7%2B%20API%2026%20%C2%B7%20arm64-111111?style=flat-square" alt="HarmonyOS 7+ API 26" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg?style=flat-square" alt="GPL-3.0 License" /></a>
</p>

<p align="center">
  <a href="https://appgallery.huawei.com/apptest/eWk8pOcovd"><strong>Join Invite Beta</strong></a> ·
  <a href="#ui-preview">UI Preview</a> ·
  <a href="#what-can-this-app-do">Core Features</a> ·
  <a href="#installation-and-usage">Installation</a> ·
  <a href="#building-and-running-from-source">Build from Source</a> ·
  <a href="#project-structure">Project Structure</a> ·
  <a href="#license-and-acknowledgments">License</a>
</p>

---

> A native proxy client built for **HarmonyOS 7 and later**—featuring an ArkTS / ArkUI interface bridged via C++ / N-API to a Go (mihomo) proxy core, with no cross-platform wrapper, no ads, and full user control over configuration.

Setting up proxy tools on native HarmonyOS NEXT often runs into friction:

- Cross-platform wrappers carry heavy dependencies, feel disconnected from system gestures and settings, and easily drop out when coordinating native VPN / TUN permissions and background tasks;
- Combining subscription updates, chained proxies, real concurrent latency testing, and per-app whitelist/blacklist routing often lacks a cohesive, visual configuration interface;
- Inspecting rule routing, DNS queries, active connections, and logs—or preventing WebRTC / STUN and dual-stack IPv6 leaks—usually lacks transparent, verifiable diagnostic views;
- Building from source can be intimidating when cross-compiling the Go core or figuring out signing configs from scratch.

**`LexiClash`** evolves continuously from [OHClash](https://github.com/peryixing-lab/OHClash), referencing and adapting [FlClash](https://github.com/chen08209/FlClash)'s Go core wrapper and the [ClashMeta (mihomo)](https://github.com/MetaCubeX/mihomo) fork to deliver a native UI and system-level TUN takeover experience on HarmonyOS devices.

> **Beta & Disclaimer**: The HarmonyOS edition is now open for invite beta on Huawei AppGallery ([Open Beta Invitation on Huawei AppGallery](https://appgallery.huawei.com/apptest/eWk8pOcovd)), supporting background keep-alive via `ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO`. **This software is for reference and learning purposes only**, licensed under [GNU GPL v3.0](LICENSE) with no warranty of any kind; this project **does not provide any proxy nodes or subscription services**—users must supply their own configurations.

---

## UI Preview

From left to right: Dashboard, Proxies, Profiles, and Tools pages (screenshots show the default state before any profile is added):

<p align="center">
  <img src="docs/screenshots/dashboard.png" width="24%" alt="Dashboard" />
  <img src="docs/screenshots/proxies.png" width="24%" alt="Proxies Page" />
  <img src="docs/screenshots/profiles.png" width="24%" alt="Profiles Page" />
  <img src="docs/screenshots/tools.png" width="24%" alt="Tools Page" />
</p>

---

## What Can This App Do?

The current source adds [batch subscription imports, profile switching, saved choice checks, subscription reviews and selective restores](docs/profile-workflows.md) and [dashboard quick switching, local data usage, cross-group search and network diagnostics](docs/network-diagnostics.md). Both guides are in Chinese. Published builds may predate these changes.

- **Dashboard & Multi-Device Adaptive Layout**: Displays real-time runtime status, speed/traffic, subscription quota/expiration reminders, and a LAN proxy sharing QR code; one-tap switching between Rule / Global / Direct modes; balanced-height Bento grid cards for tablets (2-column) and 2in1 PCs (3-column), with a persistent sidebar speed toggle and keyboard shortcuts (`Ctrl/Cmd+K/T/1-4`).
- **HarmonyOS Desktop Service Widgets & Shortcuts**: Built-in `2×2` quick toggle and `2×4` console service widgets plus long-press app icon shortcuts for high-frequency actions without opening the app.
- **Full Profile Management & Multi-Channel Import**: Supports `clash://` DeepLinks, Scan Kit camera scanning and album QR recognition, `DocumentViewPicker` local file selection, window drag-and-drop `.yaml` import, dual-channel (proxy/direct) subscription fetching, and `12h/24h/72h` silent auto-updates.
- **Encrypted Local Backup & WebDAV Cloud Sync**: Supports plaintext JSON or **PBKDF2-SHA256 + AES-256-GCM** passphrase-encrypted export/import, plus WebDAV cloud sync built on `RemoteCommunicationKit`.
- **Advanced Proxy Groups & Node Dispatch**: Browse proxy groups, one-tap select fastest node, pin favorites, filter by protocol/region, inspect node details, run 16-concurrency fast latency tests, and scroll large lists smoothly with `LazyForEach` virtualization.
- **Local nodes** can join a specific manual group per import batch. If a subscription drops a group, review the affected nodes and choose replacements for this and future updates.
- **Proxy chains** support multiple named plans per profile. Reorder hops, repair missing nodes or groups, compare the draft with the live route and preview the configuration before applying it. Failed changes roll back and can be retried.
- **Native HarmonyOS VPN Extension & 3-Tier Background Keep-Alive**: System VPN always runs with TUN enabled, supporting System / gVisor / Mixed stacks, MTU tuning, and apply-and-reconnect; combines `specialScenarioProcessing` / `taskKeeping` / `dataTransfer` 3-tier keep-alive strategies for stronger stability (see [TUN Usage Guide](docs/tun.md)).
- **Per-App Proxy Routing by Package Name**: Includes a preset library of common HarmonyOS app package names, plus automatic package-name extraction from screenshots or clipboard and batch import/export (see [Per-App Routing Guide](docs/app-routing.md)).
- **Leak Prevention & Privacy Protection**: Covers WebRTC / STUN leak prevention, dual-stack TUN takeover, proxy DNS, and UDP fallback blocking (see [Network Privacy Guide](docs/privacy.md) for behavioral details and device verification steps).
- **Keyless 6-Module IP Purity Check**: Built with reference to [IPQuality](https://github.com/peryixing-lab/IPQuality) and [MyIP](https://github.com/peryixing-lab/MyIP), integrating multi-exit dual-stack comparison, multi-DB risk factor cross-checks (`Scamalytics`, `ipquery.io`, `proxycheck.io`, `IPPure`, etc.), IANA RDAP / `ip.guide` native vs broadcast detection, 11 AI & streaming unlock probes, multi-provider DNS leak detection, 14 live DNSBL checks, SMTP 25 / 587 reachability probes, and one-tap masked Markdown report export (**for reference only**).
- **Complete Visual Diagnostics & Appearance Customization**: Built-in live `/dns/query` diagnostics, one-tap rule override creation from connections/requests, rule overview and domain/IP match testing, verified online external resource updates, one-tap redacted diagnostic report export, and theme/appearance settings.

> Currently under active iteration—stability across different devices, protocols, and network environments still benefits from wider device testing; see [CHANGELOG.md](CHANGELOG.md) for full release history.

---

## Installation and Usage

### 1. Download Release (Unsigned HAP)

Download release packages from [GitHub Releases](https://github.com/peryixing-lab/LexiClash/releases):

- `v1.3.1` provides an **ARM64 unsigned HAP** and `SHA256SUMS.txt`.
- Unsigned HAPs must be signed with your own Huawei developer certificate and device debugging profile before installation, or built and run directly from source using the steps below. Neither the repository nor Releases include personal signing certificates, keys, or debugging profiles.

### 2. Quick Tip: Extracting Package Names for Per-App Routing

Enter and check app package names under **Tools → Per-App Proxy** to control routing scope: in **Whitelist** mode only checked apps enter the VPN, while in **Blacklist** mode checked apps connect directly and all others route through the VPN. While connected, tap **Apply & Reconnect** to take effect immediately.

1. Open the target app on a normal functional screen (avoid the home screen, system popups, or recent tasks view) and take a screenshot;
2. View the full filename of that screenshot in the system Gallery details or File Manager;
3. **The last segment of the screenshot filename is the app package name** (strip the `.png` / `.jpg` extension—for example, a filename ending in `_com.example.app.png` corresponds to package name `com.example.app`);
4. Add it to the "App Package Names" list, check it, and save (see [Per-App Routing Guide](docs/app-routing.md) for more limitations and usage details).

<details open>
<summary><code>v1.6.0</code> Release Notes (Current Source)</summary>

- **Apple HIG UI & Immersive Light Polish**: Unified Phone and Tablet/2in1 visual design and spring/modal transitions, removed the solid dock backdrop patch, redesigned the adaptive launch screen, and fixed late `GRADUAL_BLUR` title-bar triggering (`0vp → 8vp` SDK defaults + removing vertical `contentStartOffset` dead zones); moved proxy view settings into a top-right glass popover and made proxy chains an inline composer with saved plans;
- **Faster VPN Reconnect & 71-App Per-App Routing**: Chunked + cached GeoData validation deferred past first paint and faster dead-session recovery for much quicker VPN reconnects; expanded per-app presets from 27 to 71 HarmonyOS apps with instant search and batch actions;
- **Dashboard, Profile & Diagnostics Upgrades**: Added Dashboard quick node switcher, daily/7-day usage charts with monthly threshold alerts, built-in YAML editor, per-profile overrides, subscription diff preview & batch import/update, backup diff review, and upgraded Connections/Rules/DNS/Logs/Providers diagnostics (see [CHANGELOG.md](CHANGELOG.md));
- Bumped app version to `1.6.0`.

</details>

<details>
<summary>Expand: <code>v1.5.0</code> Release Notes</summary>

- Added the keyless 6-module **IP Purity Check** workbench (referencing [IPQuality](https://github.com/peryixing-lab/IPQuality) and [MyIP](https://github.com/peryixing-lab/MyIP)), covering multi-DB risk factor cross-checks, native vs broadcast origin checks, 11 AI & streaming unlock tests, DNS leak detection, live DNSBL blacklists, and SMTP 25 / 587 reachability probes;
- Added a "for reference only" disclaimer in both the IP check page footer and exported Markdown reports, improved timeout resilience, post-handshake TTFB latency measurement, and layout polish;
- Bumped app version to `1.5.0`.

</details>

<details>
<summary>Expand: <code>v1.3.1</code> Release Notes</summary>

- Fixed several known issues.

</details>

<details>
<summary>Expand: <code>v1.3.0</code> Release Notes</summary>

- **Import Loop & Cloud Sync**: Supports `clash://` DeepLink, Scan Kit QR/album scanning, `DocumentViewPicker` local file picking, and window drag-and-drop import; adds plaintext / AES-256-GCM encrypted local backup & restore and real WebDAV cloud sync;
- **Dual-Channel Subscriptions & Auto-Refresh**: Supports automatic dual-channel fetching (falling back to local proxy when direct fails), `12h/24h/72h` silent auto-updates, and home-page traffic quota / expiration badges;
- **HarmonyOS Service Widgets & Shortcuts**: Adds `2×2` / `2×4` desktop service widgets and long-press app icon shortcuts;
- **Per-App Routing & Diagnostic Loop**: Built-in common HarmonyOS package-name preset library and screenshot/clipboard package-name extraction; adds mihomo `/dns/query` diagnostics, one-tap rule creation from connections/requests, rule overview and domain/IP match testing, verified online external resource updates, and redacted diagnostic report export;
- **Advanced Node Features & Performance Refactor**: Adds one-tap fastest selection per group, favorites pinning, protocol/region filters, and node detail inspection; splits high-frequency live-stream channels, eliminates home-page `ForEach` rebuilds, and migrates large lists to `LazyForEach`;
- **Tablet / 2in1 Polish & Engineering Hardening**: Adds balanced-height Bento multi-column dashboard, sidebar traffic monitor with one-tap toggle, hardware keyboard shortcuts (`Ctrl/Cmd+K/T/1-4`), and LAN sharing QR code; enables Release ArkGuard obfuscation allowlist validation and CSPRNG Tokens (see [CHANGELOG.md](CHANGELOG.md)).

</details>

<details>
<summary>Expand: <code>v1.0.1</code> Release Notes</summary>

- Added per-app proxy routing with whitelist, blacklist, package-name management, and local persistence;
- System VPN connections always enable TUN by default: removed the redundant standalone toggle while keeping stack and MTU settings;
- Optimized startup and connection flow: reduced redundant wait checks and prevented notification initialization from blocking connected state;
- Fixed switching chained proxy nodes while connected: automatically restores the previous configuration on update failure and supports direct retry;
- Improved IPv4 / IPv6, proxy DNS, and WebRTC / STUN leak prevention policies along with accompanying documentation.

</details>

---

## Building and Running from Source

### 1. Clone the Repository

```sh
git clone https://github.com/peryixing-lab/LexiClash.git yueying
cd yueying
```

The repository already includes the complete Go core wrapper, mihomo fork source code, prebuilt ARM64 native library (`entry/libs/arm64-v8a/libflclash_core.so`), and header file (`entry/src/main/cpp/prebuilt/arm64-v8a/flclash_core.h`). **No submodule initialization or separate Go installation is needed after a normal clone.** See [native/PREBUILT.md](native/PREBUILT.md) and the [Go Core Build Guide](docs/build-native.md) for artifact provenance, SHA-256 checksums, and self-build instructions.

### 2. Development Requirements

- **DevEco Studio**: **`26.0.0 Release` or later** ([Huawei Official Download](https://developer.huawei.com/consumer/cn/download/) · [Official Install Guide](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/ide-software-install) · [26.0.0 Release Notes](https://developer.huawei.com/consumer/en/doc/doccenter-release-notes/deveco-studio-new-features-2600/));
- **Developer Account & SDK**: Register and complete real-name verification at [Huawei Developer Alliance](https://developer.huawei.com/consumer/cn/), and install **HarmonyOS SDK `26.0.0`** plus the Native toolchain (both target and compatible minimum SDK are `26.0.0`; native ABI is `arm64-v8a`);
- **Target Device**: An ARM64 physical device running **HarmonyOS 7 or later**.

<details>
<summary>Expand: DevEco Studio Signing Setup and Running on Device</summary>

1. Open the repository root in DevEco Studio and wait for project sync and dependency installation to complete;
2. Open **File → Project Structure → Signing Configs → Automatically generate signing** (Chinese UI: **文件 → 项目结构 → 签名配置 → 自动生成签名文件**), and sign in with your developer account to generate local debug signing files;
3. Enable **Developer Options** and **USB Debugging** on your HarmonyOS device, connect via USB cable, and authorize debugging on the device;
4. Select the connected device and click **Run**; once built, signed, installed, and launched, import your personal subscription or node profile and grant the system VPN permission.

> Before committing code, be sure to remove the auto-written `signingConfigs` and local paths from `build-profile.json5`. Never commit certificates, keys, or passphrases to Git.

</details>

---

## Project Structure

| Path | Description |
| :--- | :--- |
| [`entry/src/main/ets/`](entry/src/main/ets/) | ArkUI pages, profile management, core control, and VPN lifecycle management |
| [`entry/src/main/cpp/`](entry/src/main/cpp/) | C++ / N-API native bridge layer and prebuilt header (`prebuilt/arm64-v8a/flclash_core.h`) |
| [`entry/libs/arm64-v8a/`](entry/libs/arm64-v8a/) | Bundled ARM64 native core shared library (`libflclash_core.so`) |
| [`native/core/`](native/core/) | Go core wrapper, OpenHarmony adaptation, and `Clash.Meta/` fork source |
| [`native/build-core.sh`](native/build-core.sh) | ARM64 native core build script (see [native/PREBUILT.md](native/PREBUILT.md) for instructions) |
| [`docs/`](docs/) | Protocol & privacy topic docs (`tun.md`, `app-routing.md`, `privacy.md`, `build-native.md`) and `screenshots/` |
| [`scripts/`](scripts/) | Local verification and icon generation helper scripts |

---

## License and Acknowledgments

- This project is open-sourced under the **GNU General Public License v3.0 (GPL-3.0)**; see [LICENSE](LICENSE) for full terms. Learning/reference notices impose no additional restrictions; any copying, modification, or distribution must comply with GPL-3.0 and the licenses of referenced components.
- **[OHClash](https://github.com/peryixing-lab/OHClash)**: My preceding project on which LexiClash builds and evolves.
- **[FlClash](https://github.com/chen08209/FlClash)**: Referenced for interaction design and used/adapted for its Go core wrapper.
- **[ClashMeta / mihomo](https://github.com/MetaCubeX/mihomo)** and **[FlClash's Clash.Meta fork](https://github.com/chen08209/Clash.Meta)**: Provide the core proxy engine and adaptation foundation.
- **[IPQuality](https://github.com/peryixing-lab/IPQuality)**: Referenced for IP purity and quality check dimensions (multi-DB risk factor matrix, Scamalytics fraud score, native vs broadcast origin detection, streaming & AI unlocks, live DNSBL blacklists, and SMTP 25 / 587 mail reachability).
- **[MyIP](https://github.com/peryixing-lab/MyIP)**: Referenced for multi-exit dual-stack comparison, DNS leak detection, and IP inspection presentation.
- **[OpenHarmony Go](https://gitcode.com/openharmony-sig/ohos_golang_go)**: Go toolchain support for the OpenHarmony platform.

> **IP Check Disclaimer**: The built-in IP purity check queries public third-party keyless data sources directly from the device (such as `ip-api`, `Scamalytics`, `ipquery.io`, `proxycheck.io`, `IPPure`, `ipwho.is`, `IP.SB`, `IANA RDAP`, `ip.guide`, and `ipleak.net`). **All inspection results are for reference only and do not guarantee absolute accuracy.**

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for complete third-party attributions, versions, and license notices; original author copyrights remain intact in their respective source directories.

> If there is strong interest in **Android, Windows, or macOS** builds, feel free to leave feedback in [Issues](https://github.com/peryixing-lab/LexiClash/issues).

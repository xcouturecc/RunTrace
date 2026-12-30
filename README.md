<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/RunTrace.png" width="76" alt="跑迹">
</p>
<h1 align="center">RunTrace · 跑迹</h1>
<p align="center">
  <strong>换了手表，跑过的路还在一起。</strong><br>
  Switch watches. Keep your running history.
</p>
<p align="center">
  <a href="#简体中文">简体中文</a>　·　<a href="#english">English</a>　·　<a href="https://github.com/xcouturecc/RunTrace/releases/latest">下载 / Download</a>　·　<a href="LICENSE">许可证 / License</a>
</p>

<p align="center">
  <img src="Docs/images/today.png" width="24%" alt="最近一次跑步 / Latest run">
  <img src="Docs/images/log.png" width="24%" alt="跑步记录 / Running log">
  <img src="Docs/images/atlas.png" width="24%" alt="轨迹回放 / Route replay">
  <img src="Docs/images/dark.png" width="24%" alt="夜间外观 / Dark mode">
</p>

## 简体中文

跑迹是一本 iPhone 跑步日志。它从佳明、高驰、Apple 健康、Intervals.icu 和 [running_page](https://github.com/yihong0618/running_page) 收集跑步，合并重复记录，画出你走过的路线。想把一场跑步同步到另一个平台，也可以单独选方向。

**适用于 iOS 26 及以上版本。** 无需注册跑迹账号，首次打开即可用截图中的示例数据体验。

> **开发分支**　这里增加了[全天心率、蓝牙心率带](Docs/Heart.md)、[今日状态与自定义 AI](Docs/Insights.md)。下方 v0.1.0 下载仍是原有正式版，不包含这些更新。

### 下载与安装

| 使用场景 | v0.1.0 正式版 |
| --- | --- |
| 在 iPhone 上使用 | [下载未签名 IPA](https://github.com/xcouturecc/RunTrace/releases/download/v0.1.0/RunTrace-unsigned.ipa)。安装前需[自行签名并配置 HealthKit](Docs/Build.md)。 |
| 在 Mac 上体验 | [下载 iOS 模拟器包](https://github.com/xcouturecc/RunTrace/releases/download/v0.1.0/RunTrace-Simulator.zip)，适用于 Apple 芯片 Mac 上的 iOS 模拟器。 |

[版本说明与校验文件](https://github.com/xcouturecc/RunTrace/releases/tag/v0.1.0) · [所有版本](https://github.com/xcouturecc/RunTrace/releases)

### 能同步到哪里

| 我的记录在 | 跑迹可以读取 | 可以自动转发摘要到 | 手动发送原始 FIT 到 |
| --- | --- | --- | --- |
| 高驰中国、COROS 美国 | 跑步、心率、可用轨迹 | Apple 健康、Intervals.icu | Strava |
| 佳明中国、Garmin 国际 | 跑步、心率、可用轨迹 | Apple 健康、Intervals.icu | Strava |
| Apple 健康 | 跑步、可用路线、按需补取心率 | Intervals.icu | — |
| Intervals.icu | 跑步摘要 | Apple 健康 | — |
| running_page | 活动 JSON 中的跑步和路线 | Apple 健康、Intervals.icu | — |

连接后默认只读。**Apple 健康 ↔ Intervals.icu** 两个方向可以分别开启。自动转发仅发送开始时间、距离和时长等摘要。发送至 Strava 需要个人访问令牌和逐次确认，完整 FIT 可能带有 GPS 和心率。当前不向佳明或高驰写回活动。

### 第一次用

1. **想看自己的跑步**　点首页右上角「同步」，选择来源。佳明用个人 API 密钥，高驰用对应地区的训练中心账号。已有文件可直接导入 FIT、GPX、TCX 或活动 JSON。
2. **想把高驰跑步写进 Apple 健康**　连接两边，在「跨平台同步」选高驰 → Apple 健康。先预览一场跑步，确认后再写入。今后的跑步可单独开启自动转同步。
3. **想保留原始轨迹发到 Strava**　打开从佳明或高驰同步的跑步，选择「原始 FIT · Strava」，核对目标账号后发送。

<p align="center">
  <img src="Docs/images/sync.png" width="30%" alt="连接数据源 / Connect a source">
  <img src="Docs/images/exchange.png" width="30%" alt="跨平台同步 / COROS to Apple Health">
  <img src="Docs/images/coach.png" width="30%" alt="今日建议 / Daily training plan">
</p>

[各平台配置、历史补传与常见问题 →](Docs/Sync.md)

### 跑完以后

- **今日**　看最近一次跑步的配速、时长、心率和真实轨迹。切换 7 天或 28 天，展开每日跑量。
- **记录**　按来源筛选。一次跑步出现在两个平台时，跑迹尝试合并，后到的轨迹可以补回原记录。
- **足迹**　叠加多次跑步，拖动时间轴回放。默认离线绘制，可切换到 Apple 地图。
- **教练**　选今天的体感和空闲时间，查看训练建议及依据。在「今日状态 · AI 分析」中，按需查看睡眠、HRV 和静息心率与自己过去 28 天的对比。
- **全天与睡眠心率**　教练页打开「全天心率 · 睡眠 · 心率带」，选择日期和来源。Apple Watch 通过 Apple 健康读取，佳明使用个人 API，高驰使用它写入 Apple 健康的记录。
- **蓝牙心率带**　在「心率带」里扫描标准蓝牙设备，查看实时心率。跑完后标记结束，继续佩戴 2 分 10 秒，查看第 1 和第 2 分钟的心率变化。
- **运动心率**　打开跑步详情查看心率曲线、峰值和相似跑步对照。可以按手表设置五个心率区间。时间、距离和心率采样充分时还会计算心率漂移。[读取范围、计算方法和设备限制 →](Docs/Heart.md)
- **AI 分析**　在「模型设置」里选 Apple 端侧模型，或填入兼容 Chat Completions 的 HTTPS 地址、密钥和模型 ID。可以只复盘一趟，也可以比较最近 7 天或 28 天。

佳明、Apple 健康可读取三项状态指标。高驰从训练中心读取 HRV 和静息心率，睡眠可从高驰写入 Apple 健康的记录补充。各项以实际授权和设备记录为准。[查看读取方式和模型配置 →](Docs/Insights.md)

<p align="center">
  <img src="Docs/images/insights.png" width="30%" alt="今日状态与个人基线 / Daily metrics and personal baselines">
  <img src="Docs/images/detail.png" width="30%" alt="运动心率与轨迹 / Heart rate and route">
  <img src="Docs/images/models.png" width="30%" alt="自定义模型 / Custom model settings">
</p>

### 数据与开发

跑步记录保存在设备上，长期凭据放在 iPhone 钥匙串。断开连接会停止相关转同步，已导入的跑步仍能查看。清空本机数据不会删除其他平台上的活动。

自定义模型需要逐次预览并确认发送。默认摘要不含体感、心率、睡眠和 HRV。即使选择附带健康指标，也不发送路线、标题、具体日期或逐点心率。

云端测试使用合成数据与模拟接口。高驰采用非官方训练中心接口，可能随平台调整失效。第三方真实账号、HealthKit 真机授权和后台刷新仍需实机验收。

[隐私说明](PRIVACY.md) · [构建与测试](Docs/Build.md) · [参与开发](CONTRIBUTING.md)

**许可证**　跑迹采用 [MIT + NO CLAUDE（MITNC-1.0）](LICENSE)。协议包含对特定使用方的排除条款，适用范围及完整条件见许可证原文。

感谢 [yihong0618/running_page](https://github.com/yihong0618/running_page) 的跑步主页和同步思路。跑迹是独立开发的 SwiftUI 客户端。

---

## English

RunTrace is a running journal for iPhone. Bring together runs from Garmin, COROS, Apple Health, Intervals.icu and [running_page](https://github.com/yihong0618/running_page). Review your routes, merge duplicate runs and choose which workouts to send to another service.

**Requires iOS 26 or later.** The app interface is currently in Simplified Chinese. Explore the sample runs shown above without creating a RunTrace account.

> **Development branch** — [All-day heart rate and Bluetooth straps](Docs/Heart.md), [daily metrics and custom AI](Docs/Insights.md) are in development. The v0.1.0 downloads below do not include these changes.

### Download and install

| Platform | v0.1.0 release |
| --- | --- |
| iPhone | [Download the unsigned IPA](https://github.com/xcouturecc/RunTrace/releases/download/v0.1.0/RunTrace-unsigned.ipa). Sign it with your Apple development team and a provisioning profile that includes HealthKit before installing. |
| Apple silicon Mac | [Download the iOS Simulator build](https://github.com/xcouturecc/RunTrace/releases/download/v0.1.0/RunTrace-Simulator.zip). Unzip it and drag `RunTrace.app` into a running iOS 26 or later simulator. |

[Release notes and checksums](https://github.com/xcouturecc/RunTrace/releases/tag/v0.1.0) · [All releases](https://github.com/xcouturecc/RunTrace/releases) · [Build guide in Chinese](Docs/Build.md)

### Sync options

| Source | Imported data | Automatic summaries to | Manual original FIT to |
| --- | --- | --- | --- |
| COROS China or US | Runs, heart rate and available routes | Apple Health, Intervals.icu | Strava |
| Garmin China or Global | Runs, heart rate and available routes | Apple Health, Intervals.icu | Strava |
| Apple Health | Runs, available routes and on-demand heart rate | Intervals.icu | — |
| Intervals.icu | Run summaries | Apple Health | — |
| running_page | Runs and routes in the activity JSON | Apple Health, Intervals.icu | — |

Connections start in read-only mode. You can enable either direction of **Apple Health ↔ Intervals.icu** independently. Automatic transfers include start time, distance and duration. GPS tracks and heart rate stay out of these summaries. Uploading an original FIT file to Strava requires a personal access token and confirmation for each run. The file may contain GPS and heart rate data. RunTrace currently cannot write activities back to Garmin or COROS.

### First run

1. **Connect a source.** Tap **同步** (Sync) at the top right. Use your personal Garmin API key or sign in to the COROS Training Hub for your region. You can also import FIT, GPX, TCX or activity JSON files.
2. **Send a COROS run to Apple Health.** Connect both services. Open **跨平台同步** (Cross-platform sync), select COROS → Apple Health, preview a run and confirm the transfer. You can enable automatic transfers for future runs separately.
3. **Send the original recording to Strava.** Open a Garmin or COROS run, tap **原始 FIT · Strava** and check the destination account before confirming.

[Source setup, historical imports and troubleshooting in Chinese](Docs/Sync.md)

### After a run

- **今日 · Today** shows your latest pace, time, heart rate and route alongside your 7-day or 28-day mileage.
- **记录 · Log** filters runs by source. RunTrace tries to merge duplicates and fill in missing routes as they arrive.
- **足迹 · Routes** overlays runs and lets you replay them on a timeline. Routes render offline by default, with Apple Maps available on demand.
- **教练 · Coach** adjusts a daily plan to how you feel and the time you have. Open **今日状态 · AI 分析** to compare sleep, HRV and resting heart rate with your own previous 28 days.
- **全天心率 · Daily heart rate** shows all-day and overnight measurements by date. Choose Apple Health for Apple Watch, Garmin's personal API for Garmin, or COROS samples shared with Apple Health.
- **心率带 · Bluetooth straps** lets you connect a standard Bluetooth LE heart rate monitor and see live readings. Mark your finish and keep wearing the sensor for another 130 seconds to review the change at one and two minutes.
- **运动心率 · Workout heart rate** shows recorded samples, average and peak heart rate, and comparisons with similar runs. Set four thresholds to split the samples into five zones. Cardiac drift requires adequate heart rate, time and distance data. [Details and limitations →](Docs/Heart.md)
- **AI 分析 · AI review** covers a single workout, 7 days or 28 days. In **模型设置**, select Apple's on-device model or enter a Chat Completions-compatible HTTPS endpoint, API key and model ID.

Garmin and Apple Health can provide all three daily metrics. COROS Training Hub supplies HRV and resting heart rate when available. You can optionally add sleep records shared by COROS with Apple Health. [Setup and limitations in Chinese →](Docs/Insights.md)

### Data and development

RunTrace stores runs on your device and long-lived credentials in the iPhone Keychain. Disconnecting a source stops its transfer rules and keeps previously imported runs. Clearing your local history leaves activities on other services untouched.

You preview and confirm each summary sent to a custom model. Perceived effort, heart rate, sleep and HRV are excluded by default. Even when you opt in, the prompt excludes GPS tracks, titles, calendar dates and raw heart rate samples.

Cloud tests use synthetic data and simulated APIs. COROS uses an unofficial Training Hub interface that may change. Live account transfers, HealthKit permissions and background refresh still need testing on physical devices.

[Privacy](PRIVACY.md) · [Build and test](Docs/Build.md) · [Contributing](CONTRIBUTING.md) (guides in Chinese)

**License** — [MIT + NO CLAUDE (MITNC-1.0)](LICENSE). This license excludes certain parties. See the full text for its scope and conditions.

RunTrace is an independent SwiftUI app inspired by [yihong0618/running_page](https://github.com/yihong0618/running_page).

[↑ 简体中文](#简体中文)

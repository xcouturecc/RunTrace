<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/RunTrace.png" width="76" alt="跑迹">
</p>
<h1 align="center">RunTrace · 跑迹</h1>
<p align="center"><strong>换了手表，跑过的路还在一起。</strong></p>
<p align="center">
  <a href="https://github.com/xcouturecc/RunTrace/releases/tag/v0.1.0">下载 v0.1.0 预发布版</a>　·　<a href="Docs/Sync.md">连接与同步</a>　·　<a href="Docs/Build.md">安装与构建</a>　·　<a href="PRIVACY.md">数据与隐私</a>
</p>

<p align="center">
  <img src="Docs/images/today.png" width="24%" alt="日出山景下的最近一次跑步">
  <img src="Docs/images/log.png" width="24%" alt="按来源查找跑步和回顾每日跑量">
  <img src="Docs/images/atlas.png" width="24%" alt="把多次跑步叠在一起回放">
  <img src="Docs/images/dark.png" width="24%" alt="夜间外观">
</p>

跑迹是一本 iPhone 跑步日志。它从佳明、高驰、Apple 健康、Intervals.icu 和 [running_page](https://github.com/yihong0618/running_page) 收集跑步，合并重复记录，画出你走过的路线。想把一场跑步同步到另一个平台，也可以单独选方向。

**适用于 iOS 26 及以上版本。** 无需注册跑迹账号，首次打开即可用截图中的示例数据体验。

### 下载与安装

| 使用场景 | v0.1.0 开发预览版 |
| --- | --- |
| 在 iPhone 上使用 | [下载未签名 IPA](https://github.com/xcouturecc/RunTrace/releases/download/v0.1.0/RunTrace-unsigned.ipa)。安装前需[自行签名并配置 HealthKit](Docs/Build.md)。 |
| 在 Mac 上体验 | [下载 iOS 模拟器包](https://github.com/xcouturecc/RunTrace/releases/download/v0.1.0/RunTrace-Simulator.zip)，适用于 Apple 芯片 Mac 上的 iOS 模拟器。 |

[版本说明与校验文件](https://github.com/xcouturecc/RunTrace/releases/tag/v0.1.0) · [所有版本](https://github.com/xcouturecc/RunTrace/releases)

## 能同步到哪里

| 我的记录在 | 跑迹可以读取 | 可以自动转发摘要到 | 手动发送原始 FIT 到 |
| --- | --- | --- | --- |
| 高驰中国、COROS 美国 | 跑步、心率、可用轨迹 | Apple 健康、Intervals.icu | Strava |
| 佳明中国、Garmin 国际 | 跑步、心率、可用轨迹 | Apple 健康、Intervals.icu | Strava |
| Apple 健康 | 跑步、可用路线 | Intervals.icu | — |
| Intervals.icu | 跑步摘要 | Apple 健康 | — |
| running_page | 活动 JSON 中的跑步和路线 | Apple 健康、Intervals.icu | — |

连接后默认只读。**Apple 健康 ↔ Intervals.icu** 两个方向可以分别开启。自动转发仅发送开始时间、距离和时长等摘要。发送至 Strava 需要个人访问令牌和逐次确认，完整 FIT 可能带有 GPS 和心率。当前不向佳明或高驰写回活动。

## 第一次用

1. **想看自己的跑步**　点首页右上角「同步」，选择来源。佳明用个人 API 密钥，高驰用对应地区的训练中心账号。已有文件可直接导入 FIT、GPX、TCX 或活动 JSON。
2. **想把高驰跑步写进 Apple 健康**　连接两边，在「跨平台同步」选高驰 → Apple 健康。先预览一场跑步，确认后再写入。今后的跑步可单独开启自动转同步。
3. **想保留原始轨迹发到 Strava**　打开从佳明或高驰同步的跑步，选择「原始 FIT · Strava」，核对目标账号后发送。

<p align="center">
  <img src="Docs/images/sync.png" width="30%" alt="连接手表和数据源">
  <img src="Docs/images/exchange.png" width="30%" alt="从高驰中国写入 Apple 健康">
  <img src="Docs/images/coach.png" width="30%" alt="根据个人体感和可用时间调整今天的训练">
</p>

[各平台配置、历史补传与常见问题 →](Docs/Sync.md)

## 跑完以后

- **今日**　看最近一次跑步的配速、时长、心率和真实轨迹。切换 7 天或 28 天，展开每日跑量。
- **记录**　按来源筛选。一次跑步出现在两个平台时，跑迹尝试合并，后到的轨迹可以补回原记录。
- **足迹**　叠加多次跑步，拖动时间轴回放。默认离线绘制，可切换到 Apple 地图。
- **教练**　选今天的体感和空闲时间，查看训练建议及依据。支持中文端侧模型的设备还可以生成趋势解读。

## 数据与开发

跑步记录保存在设备上，长期凭据放在 iPhone 钥匙串。断开连接会停止相关转同步，已导入的跑步仍能查看。清空本机数据不会删除其他平台上的活动。

云端测试使用合成数据与模拟接口。高驰采用非官方训练中心接口，可能随平台调整失效。第三方真实账号、HealthKit 真机授权和后台刷新仍需实机验收。

[隐私说明](PRIVACY.md) · [构建与测试](Docs/Build.md) · [参与开发](CONTRIBUTING.md)

感谢 [yihong0618/running_page](https://github.com/yihong0618/running_page) 的跑步主页和同步思路。跑迹是独立开发的 SwiftUI 客户端。

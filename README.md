<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/RunTrace.png" width="76" alt="RunTrace 山路图标">
</p>
<h1 align="center">RunTrace · 跑迹</h1>
<p align="center"><strong>用手表记录这一跑，用跑迹看看这些年跑过的路。</strong></p>
<p align="center">
  <a href="Docs/Sync.md">连接数据源</a>　·　<a href="Docs/Build.md">获取 iOS 构建</a>　·　<a href="PRIVACY.md">数据与隐私</a>
</p>

<p align="center">
  <img src="Docs/images/today.png" width="24%" alt="最近一跑的路线、配速和今日建议">
  <img src="Docs/images/sync.png" width="24%" alt="同步中心里的四个来源">
  <img src="Docs/images/atlas.png" width="24%" alt="将历次跑步叠加在一张轨迹图上">
  <img src="Docs/images/coach.png" width="24%" alt="根据体感调整今天的训练">
</p>

跑迹把佳明、Apple 健康和 [running_page](https://github.com/yihong0618/running_page) 里的跑步记录放到同一本 iPhone 日志里。第一次连接可以带回过去的跑步，以后打开 App 就能检查新记录。已有的路线可以离线回看。

**iOS 26+ · 开发预览版。** 截图使用示例数据。当前提供[自行构建和签名](Docs/Build.md)的方式，尚未上架 App Store。

## 接上你正在用的设备

点首页右上角的 **↻**，进入「同步中心」。连接成功后，个人记录会替换首页示例。

| 平时用什么跑步 | 第一次怎么连 |
| --- | --- |
| 佳明手表 | 选「佳明中国」或「Garmin 国际」，用自己的个人 API 密钥连接，选择近 30 天、90 天或全部历史。 |
| Apple Watch | 选「Apple 健康」，允许读取锻炼、距离和路线。 |
| 自己的 running_page | 选「running_page」，粘贴已公开的 GitHub 仓库链接或可直读的 `activities.json` 地址。 |
| 手里已有运动文件 | 选「导入文件」，可以一次选择多个 FIT、GPX、TCX 或活动 JSON 文件。 |

同一次晨跑可能既在佳明里，也在 Apple 健康里。跑迹会按来源标识、时间、距离和时长尝试合并。先收到距离、后收到路线时，能把轨迹补回原来的记录。

[如何创建密钥、补齐历史和排查同步问题 →](Docs/Sync.md)

## 跑完以后

- **今日**　看刚跑过的路线、距离、配速和心率。切换近 7 天与 28 天，展开每日跑量。
- **记录**　按来源找到某次训练。分享摘要只带距离、时长和配速。
- **足迹**　把不同日子的轨迹叠起来，拖动时间轴，看看哪些路越跑越熟。
- **教练**　选今天的体感和空闲时间，查看建议与依据。支持中文端侧模型的设备还可以生成趋势解读。

<details>
<summary>查看跑步记录和深色模式</summary>
<p align="center">
  <img src="Docs/images/log.png" width="35%" alt="跑步记录列表">
  <img src="Docs/images/dark.png" width="35%" alt="深色模式下的今日页">
</p>
</details>

## 数据留在哪里

不需要注册跑迹账号。凭据存在 iPhone 钥匙串，记录保存在设备上。断开连接后，已经同步的记录仍能查看。清空本机数据不会更改手表或来源平台上的记录。

[隐私说明](PRIVACY.md) · [构建与测试](Docs/Build.md) · [参与开发](CONTRIBUTING.md)

感谢 [yihong0618/running_page](https://github.com/yihong0618/running_page) 的跑步主页和同步思路。RunTrace 是独立开发的 SwiftUI 客户端。

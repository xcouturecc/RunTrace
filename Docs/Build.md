# 获取与构建 RunTrace

## 下载正式版

打开 [GitHub 最新正式版](https://github.com/xcouturecc/RunTrace/releases/latest)，展开 Assets。也可以直接查看 [v0.1.0](https://github.com/xcouturecc/RunTrace/releases/tag/v0.1.0) 或[所有版本](https://github.com/xcouturecc/RunTrace/releases)。

- **iPhone**　`RunTrace-unsigned.ipa` 未签名，不能直接安装。需要使用自己的 Apple 开发者团队、唯一的 App ID、HealthKit 权限和匹配的描述文件签名。也可以从源码构建，在 Xcode 的 Signing & Capabilities 中选择团队并设置 Bundle Identifier，保留 HealthKit 能力后运行到已连接的 iPhone。
- **iOS 模拟器**　在 Apple 芯片 Mac 上解压 `RunTrace-Simulator.zip`，把其中的 `RunTrace.app` 拖入已启动的 iOS 26 或更高版本模拟器。
- **文件校验**　`SHA256SUMS` 包含同一版本的 IPA 和模拟器压缩包的 SHA-256 校验值。

## 从 GitHub Actions 获取

在 [RunTrace iOS](https://github.com/xcouturecc/RunTrace/actions/workflows/ios.yml) 选择一次成功的运行，展开 Artifacts。

| 下载项 | 内容 | 保留时间 |
| --- | --- | --- |
| RunTrace-iOS（仅主分支） | 真机用 `RunTrace-unsigned.ipa`、模拟器用 `RunTrace-Simulator.zip`、`SHA256SUMS` | 14 天 |
| RunTrace-Previews | 今日、同步中心、跨平台同步、记录、足迹、教练、全天心率、睡眠心率、心率带、状态分析、模型设置、跑步详情和深色首页 | 7 天 |

仓库尚未设置 TestFlight 或商店发布。主分支、`feature/**` 分支和 Pull Request 的源码变更会触发托管 macOS 构建，文档更新不会触发。开发分支检查模拟器和真机目标，在模拟器上执行测试，仅上传合成截图，不生成 IPA 或模拟器压缩包。主分支可使用 Run workflow 重新生成产物。

### 云端 Mac 排队时

开发分支推送时使用 `macos-26-intel`，主分支继续用 Apple 芯片的 `macos-26`。模拟器跟随云端 Mac 的处理器架构。手动检查开发分支时可在 Run workflow 里选择环境，`macos-15` 使用 Xcode 26.3。

```sh
gh workflow run ios.yml --repo xcouturecc/RunTrace --ref feature/coach-recovery -f runner=macos-15
```

各环境使用相同的合成数据与测试。选择开发分支只上传界面截图。

## Xcode 工程

使用 Xcode 26 或更高版本打开 `RunTrace.xcodeproj`，选中 RunTrace scheme。最低系统 iOS 26。工程使用系统框架，无第三方 Swift 包。

| 位置 | 内容 |
| --- | --- |
| `App/Synchronizer.swift` | 设备钥匙串、凭据更新、调度、按来源提交同步结果 |
| `App/Store.swift` | 本机数据与 HealthKit 增量查询 |
| `Core/Sync.swift` | 佳明与跑步主页客户端、条件请求和原始 FIT 解包 |
| `Core/Coros.swift` | 高驰双地区登录、分页和原始文件下载 |
| `Core/Exchange.swift`、`App/Forwarding.swift` | 方向规则、Intervals.icu、HealthKit 写入与回执 |
| `Core/OriginalUpload.swift`、`App/OriginalShare.swift` | 手动发送原始 FIT、核对账号和查询 Strava 处理结果 |
| `Core/Run.swift` | 归并规则、来源标识与合成样例 |
| `Core/Coach.swift` | 跑量统计、保守的训练建议和相似训练估算 |
| `Core/Heart.swift`、`App/HeartCenter.swift` | 逐日心率、跨夜曲线、区间、恢复与心率漂移 |
| `App/ChestStrap.swift`、`App/HeartDetails.swift` | 蓝牙心率服务、实时读数、记录与本机保存 |
| `Core/Metrics.swift`、`App/HealthReader.swift` | 睡眠去重、逐项基线、HealthKit 数据与运动采样 |
| `Core/Insights.swift`、`App/InsightsView.swift` | 同配速心率对照、模型请求、摘要预览和确认 |
| `Tests/`、`UITests/` | 数据格式、模拟接口请求和界面测试 |

CI 用合成记录测试数据处理，在模拟器中检查连接入口与训练建议。不会请求私人 Garmin 密钥或读取个人健康记录。第三方接口的地区可用性、真机授权、心率带连接和锁屏接收、iOS 后台调度与设备模型需要在支持的设备上单独验收。

[同步配置](Sync.md) · [贡献说明](../CONTRIBUTING.md) · [隐私说明](../PRIVACY.md)

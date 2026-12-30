import XCTest

final class RunTraceUITests: XCTestCase {
  @MainActor private func capture(_ name: String) {
    let attachment = XCTAttachment(
      data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
    attachment.name = "runtrace-" + name + ".png"
    attachment.lifetime = .keepAlways
    add(attachment)
  }
  @MainActor func testHistoryAndRoutePreviews() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    let settings = ["-preview", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launchArguments = settings + ["-tab", "1"]
    app.launch()
    XCTAssertTrue(app.staticTexts["跑步记录"].waitForExistence(timeout: 35))
    capture("1")
    app.launchArguments = settings + ["-tab", "1", "-detail"]
    app.launch()
    XCTAssertTrue(app.buttons["reviewRun"].waitForExistence(timeout: 35))
    capture("detail")
    app.launchArguments = settings + ["-tab", "2"]
    app.launch()
    XCTAssertTrue(app.staticTexts["跑步足迹"].waitForExistence(timeout: 35))
    capture("2")
    app.launchArguments = settings + ["-AppleInterfaceStyle", "Dark"]
    app.launch()
    XCTAssertTrue(app.buttons["todayPlan"].waitForExistence(timeout: 35))
    capture("dark")
  }

  @MainActor func testHeartTabsAndDemoIsolation() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-preview", "-tab", "3", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
    ]
    app.launch()
    let open = app.buttons["heartCenter"]
    XCTAssertTrue(open.waitForExistence(timeout: 35))
    capture("3")
    open.tap()
    let night = app.buttons["睡眠"]
    XCTAssertTrue(night.waitForExistence(timeout: 15))
    XCTAssertTrue(app.staticTexts["dayRange"].waitForExistence(timeout: 12))
    capture("heart")
    night.tap()
    XCTAssertTrue(app.staticTexts["nightRange"].waitForExistence(timeout: 12))
    capture("night")
    app.buttons["心率带"].tap()
    let scan = app.buttons["scanStrap"]
    XCTAssertTrue(scan.waitForExistence(timeout: 15))
    XCTAssertFalse(scan.isEnabled)
    capture("strap")
    app.buttons["setZones"].tap()
    XCTAssertTrue(app.buttons["保存"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["保存"].isEnabled)
    app.buttons["取消"].firstMatch.tap()
    XCTAssertTrue(scan.waitForExistence(timeout: 15))
  }

  @MainActor func testModelSetupAndPrivacy() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-preview", "-tab", "3", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
    ]
    app.launch()
    let action = app.buttons["insights"]
    XCTAssertTrue(action.waitForExistence(timeout: 35))
    action.tap()
    let config = app.buttons["modelSetup"]
    XCTAssertTrue(config.waitForExistence(timeout: 15))
    capture("insights")
    if !config.isHittable { app.swipeUp() }
    config.tap()
    let option = app.buttons["自定义 API"]
    XCTAssertTrue(option.waitForExistence(timeout: 15))
    option.tap()
    let test = app.buttons["测试连接"]
    XCTAssertTrue(test.waitForExistence(timeout: 15))
    XCTAssertFalse(test.isEnabled)
    app.buttons["DeepSeek"].tap()
    XCTAssertFalse(test.isEnabled)
    let name = app.textFields["modelID"]
    XCTAssertTrue(name.exists)
    capture("models")
    name.tap()
    name.typeText("123")
    let save = app.buttons["保存"]
    XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 4))
    save.tap()
    let share = app.switches["shareVitals"].firstMatch
    XCTAssertTrue(share.waitForExistence(timeout: 15))
    let review = app.buttons["analyzeSummary"]
    if !review.isHittable { app.swipeUp() }
    review.tap()
    let outgoing = app.staticTexts["outgoingSummary"]
    XCTAssertTrue(outgoing.waitForExistence(timeout: 15))
    XCTAssertTrue(outgoing.label.contains("平均配速"))
    XCTAssertFalse(outgoing.label.contains("心率"))
    XCTAssertFalse(outgoing.label.contains("体感"))
    XCTAssertFalse(outgoing.label.contains("睡眠"))
    app.buttons["取消"].firstMatch.tap()
    XCTAssertTrue(share.waitForExistence(timeout: 15))
    if !share.isHittable { app.swipeUp() }
    share.tap()
    review.tap()
    XCTAssertTrue(outgoing.waitForExistence(timeout: 15))
    XCTAssertTrue(outgoing.label.contains("静息心率"))
    XCTAssertTrue(outgoing.label.contains("睡眠"))
    XCTAssertTrue(outgoing.label.contains("HRV"))
    app.buttons["取消"].firstMatch.tap()
  }

  @MainActor func testDashboardAndFeedback() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-preview", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launch()
    let hero = app.buttons["todayPlan"]
    XCTAssertTrue(hero.waitForExistence(timeout: 35))
    capture("0")
    app.buttons["28 天"].tap()
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS '近 28 天'")).firstMatch
        .waitForExistence(timeout: 15))
    app.buttons["7 天"].tap()
    app.buttons["expandVolume"].tap()
    XCTAssertTrue(app.staticTexts["每日跑量 · 千米"].waitForExistence(timeout: 15))
    app.buttons["expandVolume"].tap()
    hero.tap()
    let tired = app.buttons["疲惫"]
    XCTAssertTrue(tired.waitForExistence(timeout: 15))
    tired.tap()
    XCTAssertTrue(app.staticTexts["休息一天"].waitForExistence(timeout: 15))
    app.buttons["疼痛或不适"].tap()
    XCTAssertTrue(app.staticTexts["先暂停跑步"].waitForExistence(timeout: 15))
    app.buttons["正常"].tap()
    XCTAssertTrue(app.staticTexts["轻松跑 25 分钟"].waitForExistence(timeout: 15))
    let copy = app.buttons["copyPlan"]
    XCTAssertEqual(copy.label, "复制训练安排")
    if !copy.isHittable { app.swipeUp() }
    copy.tap()
    XCTAssertTrue(copy.wait(for: \.label, toEqual: "已复制", timeout: 5))
    tired.tap()
    XCTAssertTrue(app.staticTexts["休息一天"].waitForExistence(timeout: 15))
    XCTAssertTrue(copy.wait(for: \.label, toEqual: "复制训练安排", timeout: 4))
  }

  @MainActor func testCorosAndTransferSafety() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-preview", "-center", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
    ]
    app.launch()
    let coros = app.buttons["connect-corosCN"]
    XCTAssertTrue(coros.waitForExistence(timeout: 35))
    capture("sync")
    coros.tap()
    let join = app.buttons["连接并同步"]
    XCTAssertTrue(join.waitForExistence(timeout: 15))
    XCTAssertFalse(join.isEnabled)
    app.buttons["完成"].firstMatch.tap()
    let transfer = app.buttons["跨平台同步"]
    XCTAssertTrue(transfer.waitForExistence(timeout: 15))
    transfer.tap()
    XCTAssertTrue(app.buttons["连接高驰中国"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.switches["自动转同步新跑步"].exists)
    capture("exchange")
  }

  @MainActor func testDataIsolationAndReturn() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-preview", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launch()
    let open = app.buttons["syncCenter"]
    XCTAssertTrue(open.waitForExistence(timeout: 35))
    open.tap()
    let garmin = app.buttons["connect-garminCN"]
    XCTAssertTrue(garmin.waitForExistence(timeout: 15))
    garmin.tap()
    let join = app.buttons["连接并同步"]
    XCTAssertTrue(join.waitForExistence(timeout: 15))
    XCTAssertFalse(join.isEnabled)
    app.buttons["完成"].firstMatch.tap()
    let personal = app.buttons["切换到我的记录"]
    XCTAssertTrue(personal.waitForExistence(timeout: 15))
    if !personal.isHittable { app.swipeUp() }
    personal.tap()
    app.buttons["完成"].firstMatch.tap()
    XCTAssertTrue(app.buttons["导入第一条跑步记录"].waitForExistence(timeout: 15))
    open.tap()
    if !app.buttons["查看示例数据"].isHittable { app.swipeUp() }
    app.buttons["查看示例数据"].tap()
    app.buttons["完成"].firstMatch.tap()
    XCTAssertTrue(app.buttons["切换示例数据"].waitForExistence(timeout: 15))
  }
}

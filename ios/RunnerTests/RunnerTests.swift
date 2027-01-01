import BackgroundTasks
import UserNotifications
import Flutter
import UIKit
import XCTest
import StoreKit
@testable import Runner

class RunnerTests: XCTestCase {
  func testManualReportProgressDefaultsToSystemAndPreservesOptOut() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertTrue(defaults.usesSystemReportProgress)
    defaults.usesSystemReportProgress = false
    let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
    XCTAssertFalse(reopened.usesSystemReportProgress)
    reopened.usesSystemReportProgress = true
    XCTAssertTrue(defaults.usesSystemReportProgress)
  }

  @MainActor
  func testContinuedReportIncludesStageFromSubmission() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("Requires iOS 26") }
    XCTAssertEqual(ContinuedReports.compactSubtitle("撰写报告 · 10 条资讯 · 8 篇原文"), "撰写报告 · 10 条资讯 · 8 篇原文")
    XCTAssertEqual(ContinuedReports.compactSubtitle("Writing · 2/4 · " + String(repeating: "x", count: 60)), "Writing · 2/4")
    for title in ["资讯报告", "综合报告", "趋势研究", "News report"] {
      let stage = title == "News report" ? "Preparing" : "准备中"
      let request = ContinuedReports.request(identifier: "org.bitlap.assets.report.0", title: title, subtitle: stage, locale: Locale(identifier: "zh-Hans"))
      XCTAssertEqual(request.title, "\(title) · 0%")
      XCTAssertEqual(request.subtitle, stage)
      for percent in [0, 1, 45, 99, 100] {
        let label = ContinuedReports.progressTitle(title, percent: percent, locale: Locale(identifier: "zh-Hans"))
        XCTAssertEqual(label, "\(title) · \(percent)%")
      }
      XCTAssertTrue(ContinuedReports.progressTitle(title, percent: 45, locale: Locale(identifier: "fr-FR")).hasSuffix("45 %"))
      XCTAssertEqual(request.strategy, .fail)
    }
  }

  @MainActor
  func testReportLinksRouteOnlyExactTaskIDs() throws {
    guard #available(iOS 16.2, *) else { throw XCTSkip("Requires iOS 16.2") }
    for id in ["report-12345-1", "report-12345-2"] {
      let attributes = ReportActivity(startedAt: Date(), requestID: id, title: "Report",
                                      cancel: "Cancel", locale: "en")
      XCTAssertEqual(AppDelegate.widgetDestination(try XCTUnwrap(attributes.destination)), "explore:task:" + id)
    }
    for path in ["", "report-12", "report-1-2?x=3", "foo/report-1-2", "report-1-2/"] {
      XCTAssertNil(AppDelegate.widgetDestination(try XCTUnwrap(URL(string: "iassets://report/" + path))))
    }
  }

  func testReportActivityKeepsStartTimeAcrossStageChanges() throws {
    guard #available(iOS 16.2, *) else { throw XCTSkip("Requires iOS 16.2") }
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let attributes = ReportActivity(startedAt: start, requestID: "test", title: "综合报告",
                                    cancel: "取消", locale: "zh-Hans")
    let encoded = try JSONEncoder().encode(attributes)
    let decoded = try JSONDecoder().decode(ReportActivity.self, from: encoded)
    XCTAssertEqual(decoded.startedAt, start)
    XCTAssertEqual(decoded.requestID, "test")
    let state = ReportActivity.ContentState(units: 450, stage: "撰写中")
    let data = try JSONEncoder().encode(state)
    let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertNil(fields["startedAt"])
  }

  func testActivityResultStateIsDistinctFromRunningProgress() throws {
    guard #available(iOS 16.2, *) else { throw XCTSkip("Needs ActivityKit") }
    typealias State = ReportActivity.ContentState
    let old = Data(#"{"units":500,"stage":"Reading"}"#.utf8)
    XCTAssertNil(try JSONDecoder().decode(State.self, from: old).succeeded)
    for ok in [true, false] {
      let state = State(units: ok ? 1000 : 0, stage: ok ? "Ready" : "Timeout", succeeded: ok)
      XCTAssertEqual(try JSONDecoder().decode(State.self, from: JSONEncoder().encode(state)), state)
    }
  }

  func testManualReportBackgroundConfiguration() throws {
    let bundle = Bundle.main
    let prefix = try XCTUnwrap(bundle.bundleIdentifier)
    let ids = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])
    for index in 0..<4 {
      XCTAssertTrue(ids.contains("\(prefix).report.\(index)"))
    }
    XCTAssertTrue(ids.contains("explore-refresh"))
    let modes = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])
    XCTAssertTrue(modes.contains("processing") && modes.contains("fetch"))
    XCTAssertEqual(bundle.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool, true)
  }

  @MainActor
  func testNotificationTapRouting() {
    var router = NotificationTapRouter()
    let now = Date()
    let content = UNMutableNotificationContent()
    func request(_ id: String) -> UNNotificationRequest {
      UNNotificationRequest(identifier: id, content: content, trigger: nil)
    }
    XCTAssertEqual(router.destination(for: request("iAssets.explore.calendar.123"), delivered: now), "explore:calendar:bls")
    let feed = request("iAssets.explore.event.research.feed")
    XCTAssertEqual(router.destination(for: feed, delivered: now), "explore:feed:")
    XCTAssertNil(router.destination(for: feed, delivered: now))
    XCTAssertEqual(router.destination(for: feed, delivered: now.addingTimeInterval(30)), "explore:feed:")
    content.userInfo = ["targetKey": "opaque"]
    XCTAssertEqual(router.destination(for: request("iAssets.explore.event.research.feed"), delivered: now), "explore:feed:opaque")
    XCTAssertEqual(router.destination(for: request("iAssets.explore.event.research.reports"), delivered: now), "explore:reports:opaque")
    XCTAssertNil(router.destination(for: request("other"), delivered: now))
    content.userInfo = ["dates": "2026-12-30"]
    XCTAssertEqual(router.destination(for: request("iAssets.maturity.0"), delivered: now), "income:2026-12-30")
  }

  @MainActor
  func testReadingTranslationPreservesChineseScript() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("Requires iOS 26") }
    for tag in ["zh-CN", "zh-Hans-SG"] {
      XCTAssertEqual(ExploreBridge.readingLanguage(tag).script?.identifier, "Hans")
    }
    for tag in ["zh-TW", "zh-Hant-HK", "zh-MO"] {
      XCTAssertEqual(ExploreBridge.readingLanguage(tag).script?.identifier, "Hant")
    }
    XCTAssertEqual(ExploreBridge.readingLanguage("en-US").languageCode?.identifier, "en")
  }


  @MainActor
  func testReadingTargetResolvesSystemLanguagePairs() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("Requires iOS 26") }
    let choices = ["en-US", "zh-Hans-CN", "zh-Hant-TW", "pt-BR", "pt-PT"].map { Locale.Language(identifier: $0) }
    XCTAssertEqual(ExploreBridge.readingLanguage("en-GB", supported: choices), choices[0])
    XCTAssertEqual(ExploreBridge.readingLanguage("zh-HK", supported: choices), choices[2])
    XCTAssertEqual(ExploreBridge.readingLanguage("pt-PT", supported: choices), choices[4])
    XCTAssertEqual(ExploreBridge.readingLanguage("pt-BR", supported: choices), choices[3])
  }

  func testCloudReplicaReplacementAndControlledPaths() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let device = UUID().uuidString
    try StorageCloudBridge.writeReplica(root: root, name: "stock_state.json", device: device, content: "{\"revision\":1}")
    try StorageCloudBridge.writeReplica(root: root, name: "stock_state.json", device: device, content: "{\"revision\":2}")
    let target = root.appendingPathComponent("stock_state.json.replicas/" + device + ".json")
    XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "{\"revision\":2}")
    try StorageCloudBridge.writeReplica(root: root, name: "profit_sync_state.json", device: device, content: "{\"revision\":1}")
    XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("profit_sync_state.json.replicas/" + device + ".json").path))
    try StorageCloudBridge.writeReplica(root: root, name: "portfolio_history.json", device: device, content: "{\"revision\":1}")
    XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("portfolio_history.json.replicas/" + device + ".json").path))
    XCTAssertThrowsError(try StorageCloudBridge.writeReplica(root: root, name: "../settings.json", device: device, content: "{}"))
    XCTAssertThrowsError(try StorageCloudBridge.writeReplica(root: root, name: "stock_state.json", device: "../outside", content: "{}"))
    XCTAssertThrowsError(try StorageCloudBridge.writeReplica(root: root, name: "stock_state.json", device: device, content: "[]"))
    XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "{\"revision\":2}")
  }

  func testCloudIdentityComparesDecodedTokensAndPreservesOnSignOut() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("sync_account_identity.plist")
    let first = try StorageCloudBridge.accountIdentity(token: NSString(string: "account-a"), at: file)
    XCTAssertNotNil(first)
    XCTAssertEqual(try StorageCloudBridge.accountIdentity(token: NSString(string: "account-a"), at: file), first)
    XCTAssertNil(try StorageCloudBridge.accountIdentity(token: nil, at: file))
    XCTAssertEqual(try StorageCloudBridge.accountIdentity(token: NSString(string: "account-a"), at: file), first)
    XCTAssertNotEqual(try StorageCloudBridge.accountIdentity(token: NSString(string: "account-b"), at: file), first)
    XCTAssertEqual(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
  }

  func testCloudAccountBoundaryGuardsReadsAndWrites() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let device = UUID().uuidString
    try StorageCloudBridge.writeReplica(root: root, name: "stock_state.json", device: device, content: "{}", expectedAccount: "old", identity: { "old" })
    XCTAssertEqual(try StorageCloudBridge.readReplica(root: root, name: "stock_state.json", leaf: device + ".json", expectedAccount: "old", identity: { "old" }), "{}")
    XCTAssertThrowsError(try StorageCloudBridge.readReplica(root: root, name: "stock_state.json", leaf: device + ".json", expectedAccount: "old", identity: { "new" }))
    XCTAssertThrowsError(try StorageCloudBridge.writeReplica(root: root, name: "stock_state.json", device: device, content: "{\"changed\":true}", expectedAccount: "old", identity: { "new" }))
    XCTAssertThrowsError(try StorageCloudBridge.readReplica(root: root, name: "stock_state.json", leaf: "../outside.json", expectedAccount: "old", identity: { "old" }))
    var checks = 0
    XCTAssertThrowsError(try StorageCloudBridge.readReplica(root: root, name: "stock_state.json", leaf: device + ".json", expectedAccount: "old", identity: { checks += 1; return checks == 1 ? "old" : "new" }))
    let target = root.appendingPathComponent("stock_state.json.replicas/" + device + ".json")
    XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "{}")
  }

  func testCloudPreparationDoesNotRequireDownloadingLocalFiles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data("[]".utf8).write(to: root.appendingPathComponent("stocks.json"))
    XCTAssertTrue(["profit_history_daily.json", "profit_history_intraday.json", "today_baseline.json"].allSatisfy { StorageCloudBridge.legacyNames.contains($0) })
    let result = try StorageCloudBridge.prepare(root)
    XCTAssertEqual(result["protocol"] as? Int, 1)
    XCTAssertEqual(result["pending"] as? Bool, false)
  }

  func testSyncIdentityIsStableAndDoesNotMigrateOrSynchronize() throws {
    var saved: Data?
    let read: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = { _, result in
      guard let saved else { return errSecItemNotFound }
      result?.pointee = saved as CFData
      return errSecSuccess
    }
    let add: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = { attributes, _ in
      let attributes = attributes as NSDictionary
      XCTAssertEqual(attributes[kSecAttrAccessible] as? String, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
      XCTAssertEqual(attributes[kSecAttrSynchronizable] as? Bool, false)
      saved = attributes[kSecValueData] as? Data
      return errSecSuccess
    }
    let first = try StorageCloudBridge.deviceIdentity(read: read, add: add)
    let components = first.split(separator: "_")
    XCTAssertEqual(components.count, 2)
    XCTAssertTrue(components.allSatisfy { UUID(uuidString: String($0)) != nil })
    XCTAssertEqual(try StorageCloudBridge.deviceIdentity(read: read, add: add), first)
  }

  func testUnavailableKeychainDoesNotInventPersistentIdentity() {
    XCTAssertThrowsError(try StorageCloudBridge.deviceIdentity(read: { _, _ in errSecMissingEntitlement }, add: { _, _ in
      XCTFail("A failed read must not replace an existing identity")
      return errSecSuccess
    }))
  }

  func testSyncInstallationMarkerIsExcludedFromBackupAndRotatesAfterRemoval() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let first = try StorageCloudBridge.installationIdentity(at: root)
    XCTAssertEqual(try StorageCloudBridge.installationIdentity(at: root), first)
    let file = root.appendingPathComponent("sync_installation.id")
    XCTAssertEqual(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    try FileManager.default.removeItem(at: file)
    XCTAssertNotEqual(try StorageCloudBridge.installationIdentity(at: root), first)
  }

  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  func testLegacyCutoffIsStrictAndProductionOnly() {
    for offset in [-1.0, 0, 1] {
      XCTAssertEqual(ProEntitlementPolicy.grantsLegacy(
        bundleID: "org.bitlap.assets", expectedBundleID: "org.bitlap.assets",
        environment: .production, originalPurchaseDate: now.addingTimeInterval(offset),
        cutoff: now), offset < 0)
    }
    XCTAssertFalse(ProEntitlementPolicy.grantsLegacy(
      bundleID: "org.bitlap.assets", expectedBundleID: "org.bitlap.assets",
      environment: .sandbox, originalPurchaseDate: .distantPast, cutoff: now))
    XCTAssertFalse(ProEntitlementPolicy.grantsLegacy(
      bundleID: "other.app", expectedBundleID: "org.bitlap.assets",
      environment: .production, originalPurchaseDate: .distantPast, cutoff: now))
    XCTAssertFalse(ProEntitlementPolicy.grantsLegacy(
      bundleID: "org.bitlap.assets", expectedBundleID: "org.bitlap.assets",
      environment: .production, originalPurchaseDate: .distantPast, cutoff: nil))
  }

  func testLifetimeRequiresCorrectIDTypeAndNoRevocation() {
    XCTAssertTrue(ProEntitlementPolicy.grantsLifetime(
      productID: ProEntitlementPolicy.lifetime, productType: .nonConsumable,
      revoked: false, upgraded: false))
    for id in [ProEntitlementPolicy.monthly, ProEntitlementPolicy.yearly, "unrelated"] {
      XCTAssertFalse(ProEntitlementPolicy.grantsLifetime(
        productID: id, productType: .nonConsumable, revoked: false, upgraded: false))
    }
    for type in [Product.ProductType.autoRenewable, .consumable] {
      XCTAssertFalse(ProEntitlementPolicy.grantsLifetime(
        productID: ProEntitlementPolicy.lifetime, productType: type,
        revoked: false, upgraded: false))
    }
    for flags in [(true, false), (false, true)] {
      XCTAssertFalse(ProEntitlementPolicy.grantsLifetime(
        productID: ProEntitlementPolicy.lifetime, productType: .nonConsumable,
        revoked: flags.0, upgraded: flags.1))
    }
  }

  func testBothSubscriptionsRequireFutureExpiry() {
    for id in [ProEntitlementPolicy.monthly, ProEntitlementPolicy.yearly] {
      for offset in [-1.0, 0, 1] {
        let expiry = now.addingTimeInterval(offset)
        XCTAssertEqual(ProEntitlementPolicy.subscriptionExpiry(
          productID: id, productType: .autoRenewable, revoked: false,
          upgraded: false, expiration: expiry, now: now), offset > 0 ? expiry : nil)
      }
      XCTAssertNil(ProEntitlementPolicy.subscriptionExpiry(
        productID: id, productType: .autoRenewable, revoked: false,
        upgraded: false, expiration: nil, now: now))
    }
  }

  func testRevokedUpgradedOrMismatchedSubscriptionsCannotUnlock() {
    for id in [ProEntitlementPolicy.lifetime, "unrelated"] {
      XCTAssertNil(ProEntitlementPolicy.subscriptionExpiry(
        productID: id, productType: .autoRenewable, revoked: false,
        upgraded: false, expiration: .distantFuture, now: now))
    }
    for flags in [(true, false), (false, true)] {
      XCTAssertNil(ProEntitlementPolicy.subscriptionExpiry(
        productID: ProEntitlementPolicy.monthly, productType: .autoRenewable,
        revoked: flags.0, upgraded: flags.1, expiration: .distantFuture, now: now))
    }
    XCTAssertNil(ProEntitlementPolicy.subscriptionExpiry(
      productID: ProEntitlementPolicy.monthly, productType: .nonConsumable,
      revoked: false, upgraded: false, expiration: .distantFuture, now: now))
  }

  func testGracePeriodUsesItsOwnDeadline() {
    let expiredBillingPeriod = now.addingTimeInterval(-60)
    let graceDeadline = now.addingTimeInterval(60)
    XCTAssertNil(ProEntitlementPolicy.subscriptionExpiry(
      productID: ProEntitlementPolicy.yearly, productType: .autoRenewable,
      revoked: false, upgraded: false, expiration: expiredBillingPeriod, now: now))
    XCTAssertEqual(ProEntitlementPolicy.subscriptionExpiry(
      productID: ProEntitlementPolicy.yearly, productType: .autoRenewable,
      revoked: false, upgraded: false, expiration: graceDeadline, now: now), graceDeadline)
    XCTAssertNil(ProEntitlementPolicy.subscriptionExpiry(
      productID: ProEntitlementPolicy.yearly, productType: .autoRenewable,
      revoked: false, upgraded: false, expiration: graceDeadline, now: graceDeadline))
  }

  func testPermanentEntitlementsTakePriorityOverSubscription() {
    XCTAssertEqual(ProEntitlementPolicy.kind(
      legacy: true, lifetime: true, expiry: .distantFuture, now: now), "legacy")
    XCTAssertEqual(ProEntitlementPolicy.kind(
      legacy: false, lifetime: true, expiry: .distantFuture, now: now), "lifetime")
    XCTAssertEqual(ProEntitlementPolicy.kind(
      legacy: false, lifetime: false, expiry: .distantFuture, now: now), "subscription")
    for expiry in [nil, now, now.addingTimeInterval(-1)] {
      XCTAssertEqual(ProEntitlementPolicy.kind(
        legacy: false, lifetime: false, expiry: expiry, now: now), "free")
    }
  }

  func testWidgetPrivacyFlagIsSharedAndSnapshotRedactsEveryAmount() {
    let key = AssetWidgetSnapshotStore.hideAmountsKey
    let local = UserDefaults.standard
    let shared = UserDefaults(suiteName: AssetWidgetSnapshotStore.group)
    let oldLocal = local.object(forKey: key)
    let oldShared = shared?.object(forKey: key)
    defer {
      if let oldLocal { local.set(oldLocal, forKey: key) }
      else { local.removeObject(forKey: key) }
      if let oldShared { shared?.set(oldShared, forKey: key) }
      else { shared?.removeObject(forKey: key) }
    }

    AssetWidgetSnapshotStore.setPrivacyPreference(key, value: true)
    XCTAssertTrue(local.bool(forKey: key))
    XCTAssertTrue(shared?.bool(forKey: key) ?? false)
    XCTAssertTrue(AssetWidgetSnapshotStore.privacyIsEnabled)

    let snapshot = AssetWidgetSnapshot(
      schema: 1, currency: "USD", language: "zh", updatedAtMillis: 1,
      incomplete: false, hidden: false, total: "$100", stocks: "$40",
      crypto: "$30", other: "$30")
    let protected = AssetWidgetSnapshotStore.protectedSnapshot(snapshot, privacyEnabled: true)
    XCTAssertTrue(protected.hidden)
    XCTAssertNil(protected.total)
    XCTAssertNil(protected.stocks)
    XCTAssertNil(protected.crypto)
    XCTAssertNil(protected.other)
  }

  func testExchangeCredentialMigrationUsesUnlockedSynchronizableItems() throws {
    let keychain = CredentialKeychainFixture()
    let a = keychain.connection("a"), b = keychain.connection("b")
    keychain.legacy = try JSONSerialization.data(withJSONObject: [a, b])
    let rows = try keychain.rows()
    XCTAssertEqual(rows.compactMap { $0["id"] as? String }, ["a", "b"])
    XCTAssertEqual(rows[0]["secret"] as? String, "test-secret")
    XCTAssertNil(keychain.legacy)
    XCTAssertEqual(keychain.writes.count, 2)
    for q in keychain.writes {
      XCTAssertEqual(q[kSecAttrSynchronizable as String] as? Bool, true)
      XCTAssertEqual(q[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlocked as String)
    }
  }

  func testExchangeCredentialPartialMigrationCanRetryWithoutReplacingCloudValues() throws {
    let keychain = CredentialKeychainFixture()
    let original = try JSONSerialization.data(withJSONObject: [keychain.connection("a"), keychain.connection("b")])
    keychain.legacy = original
    keychain.failAdd = ["b"]
    XCTAssertThrowsError(try keychain.store.connections())
    XCTAssertEqual(keychain.legacy, original)
    var changed = keychain.connection("a")
    changed["name"] = "Other device"
    keychain.values[ExchangeCredentialStore.service + "/a"] = try JSONSerialization.data(withJSONObject: changed)
    keychain.failAdd = []
    let rows = try keychain.rows()
    XCTAssertEqual(rows[0]["name"] as? String, "Other device")
    XCTAssertEqual(rows.count, 2)
    XCTAssertNil(keychain.legacy)
  }

  func testExchangeMalformedLegacyAndLockedKeychainDoNotEraseData() throws {
    let keychain = CredentialKeychainFixture()
    let malformed = Data("[{\"id\":\"a\"},null]".utf8)
    keychain.legacy = malformed
    XCTAssertThrowsError(try keychain.store.connections())
    XCTAssertEqual(keychain.legacy, malformed)
    XCTAssertTrue(keychain.writes.isEmpty)
    keychain.legacy = try JSONSerialization.data(withJSONObject: [keychain.connection("a")])
    let saved = keychain.values
    keychain.locked = true
    XCTAssertThrowsError(try keychain.store.connections())
    XCTAssertThrowsError(try keychain.store.remove(["a"]))
    XCTAssertEqual(keychain.values, saved)
  }

  func testExchangeRemovalPropagatesAndDelayedLegacyCannotRestoreIt() throws {
    let keychain = CredentialKeychainFixture()
    try keychain.store.save("a", value: keychain.string(keychain.connection("a")))
    try keychain.store.save("b", value: keychain.string(keychain.connection("b")))
    try keychain.store.remove(["a"])
    XCTAssertNil(keychain.values[ExchangeCredentialStore.service + "/a"])
    let tombstone = keychain.values[ExchangeCredentialStore.service + ".deleted/a"]!
    let fields = try JSONSerialization.jsonObject(with: tombstone) as! [String: Any]
    XCTAssertEqual(Set(fields.keys), ["id", "deleted"])
    XCTAssertEqual(fields["deleted"] as? Bool, true)
    // 旧设备先迁入了已删条目，随后删除标记才抵达；删除仍然优先。
    keychain.values[ExchangeCredentialStore.service + "/a"] = try JSONSerialization.data(withJSONObject: keychain.connection("a"))
    keychain.legacy = try JSONSerialization.data(withJSONObject: [keychain.connection("a")])
    XCTAssertEqual(try keychain.rows().compactMap { $0["id"] as? String }, ["b"])
    XCTAssertNil(keychain.values[ExchangeCredentialStore.service + "/a"])
    XCTAssertThrowsError(try keychain.store.save("a", value: keychain.string(keychain.connection("a"))))
    XCTAssertEqual(keychain.values[ExchangeCredentialStore.service + ".deleted/a"], tombstone)
  }

  func testExchangePerConnectionWritePreservesOtherDeviceChangesAndRejectsMismatchedIDs() throws {
    let keychain = CredentialKeychainFixture()
    try keychain.store.save("a", value: keychain.string(keychain.connection("a")))
    try keychain.store.save("remote", value: keychain.string(keychain.connection("remote")))
    var changed = keychain.connection("a")
    changed["name"] = "Updated"
    try keychain.store.save("a", value: keychain.string(changed))
    XCTAssertEqual(try keychain.rows().count, 2)
    let saved = keychain.values
    XCTAssertThrowsError(try keychain.store.save("different", value: keychain.string(changed)))
    XCTAssertEqual(keychain.values, saved)
  }

  func testWidgetUpdateTimeUsesLocalizedDateAndSeconds() {
    let date = ISO8601DateFormatter().date(from: "2026-11-05T13:25:58Z")!
    let snapshot = AssetWidgetSnapshot(
      schema: 1, currency: "USD", language: "zh", updatedAtMillis: Int64(date.timeIntervalSince1970 * 1000),
      incomplete: false, hidden: false, total: nil, stocks: nil, crypto: nil, other: nil)
    let timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
    XCTAssertEqual(snapshot.formattedUpdateTime(language: "zh", timeZone: timeZone), "11月5日 21:25:58")
    let traditional = snapshot.formattedUpdateTime(language: "zh_Hant", timeZone: timeZone)
    XCTAssertTrue(traditional.contains("11月5日"))
    XCTAssertTrue(traditional.contains("9:25:58"))
    // iOS 27 使用灵活时段“晚上”，旧系统使用上午/下午格式。
    XCTAssertTrue(traditional.contains("下午") || traditional.contains("晚上"), traditional)
    let english = snapshot.formattedUpdateTime(language: "en", timeZone: timeZone)
    XCTAssertTrue(english.contains("Nov 5"))
    XCTAssertTrue(english.contains("9:25:58"))
    XCTAssertTrue(english.contains("PM"))
    let french = snapshot.formattedUpdateTime(language: "fr", timeZone: timeZone)
    XCTAssertTrue(french.contains("21:25:58"))
    let previousDay = snapshot.formattedUpdateTime(language: "en", timeZone: TimeZone(secondsFromGMT: -14 * 3600)!)
    XCTAssertTrue(previousDay.contains("Nov 4"))
  }

}

/// 注入系统 Keychain 适配器，只使用假凭证，不访问真实钥匙串或 iCloud。
private final class CredentialKeychainFixture {
  var values = [String: Data]()
  var writes = [[String: Any]]()
  var failAdd = Set<String>()
  var locked = false
  var legacy: Data? {
    get { values[ExchangeCredentialStore.legacyService + "/connections-v1"] }
    set { values[ExchangeCredentialStore.legacyService + "/connections-v1"] = newValue }
  }
  func key(_ q: [String: Any]) -> String {
    (q[kSecAttrService as String] as! String) + "/" + (q[kSecAttrAccount as String] as! String)
  }
  lazy var store = ExchangeCredentialStore(read: { [unowned self] query, result in
    if self.locked { return errSecInteractionNotAllowed }
    let q = query as! [String: Any]
    if q[kSecMatchLimit as String] as? String == kSecMatchLimitAll as String {
      let prefix = (q[kSecAttrService as String] as! String) + "/"
      let matches = self.values.filter { $0.key.hasPrefix(prefix) }.map {
        [kSecAttrAccount as String: String($0.key.dropFirst(prefix.count)), kSecValueData as String: $0.value] as [String: Any]
      }
      if matches.isEmpty { return errSecItemNotFound }
      result?.pointee = matches as CFArray
    } else {
      guard let data = self.values[self.key(q)] else { return errSecItemNotFound }
      result?.pointee = data as CFData
    }
    return errSecSuccess
  }, add: { [unowned self] query, _ in
    let q = query as! [String: Any]
    if self.failAdd.contains(q[kSecAttrAccount as String] as! String) { return errSecNotAvailable }
    let key = self.key(q)
    if self.values[key] != nil { return errSecDuplicateItem }
    self.writes.append(q)
    self.values[key] = q[kSecValueData as String] as? Data
    return errSecSuccess
  }, update: { [unowned self] query, attrs in
    let q = query as! [String: Any], attrs = attrs as! [String: Any]
    let key = self.key(q)
    guard self.values[key] != nil else { return errSecItemNotFound }
    self.writes.append(q.merging(attrs) { _, new in new })
    self.values[key] = attrs[kSecValueData as String] as? Data
    return errSecSuccess
  }, delete: { [unowned self] query in
    let q = query as! [String: Any]
    return self.values.removeValue(forKey: self.key(q)) == nil ? errSecItemNotFound : errSecSuccess
  })
  func connection(_ id: String) -> [String: Any] {
    ["id": id, "exchange": "binance", "name": "Test", "region": "global", "apiKey": "test-key", "secret": "test-secret"]
  }
  func string(_ row: [String: Any]) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: row), as: UTF8.self)
  }
  func rows() throws -> [[String: Any]] {
    try JSONSerialization.jsonObject(with: Data(store.connections().utf8)) as! [[String: Any]]
  }
}

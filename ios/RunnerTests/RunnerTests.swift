import Flutter
import UIKit
import XCTest
import StoreKit
@testable import Runner

class RunnerTests: XCTestCase {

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
    XCTAssertTrue(traditional.contains("下午"))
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

import Flutter
import StoreKit
import StoreKitTest
import XCTest
@testable import Runner

/// 使用苹果本地测试商店验证生产环境的 StoreKit 适配器。
/// 不依赖苹果账户或 App Store 服务端，也不会产生真实付款。
final class ProStoreKitTests: XCTestCase {
  @MainActor
  private func withStore(_ body: (SKTestSession, ProStore) async throws -> Void) async throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Pro", withExtension: "storekit"))
    let session = try SKTestSession(contentsOf: url)
    session.resetToDefaultState()
    session.disableDialogs = true
    session.clearTransactions()
    defer {
      session.clearTransactions()
      session.resetToDefaultState()
    }
    let products = try await Product.products(for: ProEntitlementPolicy.ids)
    guard Set(products.map(\.id)) == ProEntitlementPolicy.ids else {
      XCTFail("Local StoreKit catalog is unavailable; run the ProStoreKit scheme with its test plan")
      return
    }
    let store = ProStore()
    _ = try await waitForKind(store, "free")
    try await body(session, store)
  }

  @MainActor
  private func call(_ store: ProStore, _ method: String, _ args: [String: Any]? = nil) async throws -> Any? {
    var response: Any?
    await store.handle(FlutterMethodCall(methodName: method, arguments: args),
                       result: { response = $0 }, background: false)
    if let error = response as? FlutterError {
      throw NSError(domain: "ProStoreKitTests", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "\(error.code): \(error.message ?? "")"])
    }
    return response
  }

  @MainActor
  private func status(_ store: ProStore) async throws -> [String: Any] {
    let response = try await call(store, "status", ["legacyCutoff": "2026-11-01T00:00:00Z"])
    return try XCTUnwrap(response as? [String: Any])
  }

  @MainActor
  private func waitForKind(_ store: ProStore, _ expected: String) async throws -> [String: Any] {
    // StoreKit 状态变更操作返回时，权益事件流可能尚未完成更新。
    for _ in 0..<50 {
      let value = try await status(store)
      if value["kind"] as? String == expected { return value }
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    XCTFail("StoreKit entitlement did not become \(expected) within the bounded wait")
    return try await status(store)
  }

  @MainActor
  func testCatalogLoadsAllThreeRealStoreKitProductsWithoutGrantingLegacy() async throws {
    try await withStore { _, store in
      let value = try await self.status(store)
      let products = try XCTUnwrap(value["products"] as? [[String: Any]])
      XCTAssertEqual(Set(products.compactMap { $0["id"] as? String }), ProEntitlementPolicy.ids)
      XCTAssertTrue(products.allSatisfy { !(($0["price"] as? String) ?? "").isEmpty })
      XCTAssertEqual(value["kind"] as? String, "free")
      XCTAssertEqual(value["legacyVerified"] as? Bool, true)
      XCTAssertEqual(value["appTransactionEnvironment"] as? String, "testing")
    }
  }

  @MainActor
  func testMonthlyTrialIsAnAppleIntroductoryTransactionAndNotOfferedTwice() async throws {
    try await withStore { session, store in
      guard let verification = try? await AppTransaction.shared,
            case .verified(let app) = verification, app.environment == .xcode else {
        return XCTFail("The Xcode test store is unavailable; do not open a sandbox or production checkout")
      }
      let initial = try await self.status(store)
      let catalog = try XCTUnwrap(initial["products"] as? [[String: Any]])
      let monthly = try XCTUnwrap(catalog.first { $0["id"] as? String == ProEntitlementPolicy.monthly })
      guard monthly["trialMonths"] as? Int == 1, monthly["trialPrice"] is String else {
        return XCTFail("The local StoreKit trial configuration could not be activated; do not fall back to the real store")
      }
      // The local Apple trial transaction does not replace production acquisition
      // and account-eligibility verification, which need sandbox/device coverage.
      let loaded = try await Product.products(for: [ProEntitlementPolicy.monthly])
      let product = try XCTUnwrap(loaded.first)
      let result = try await product.purchase()
      guard case .success(.verified(let purchase)) = result else {
        return XCTFail("Local trial purchase was not verified")
      }
      await purchase.finish()
      let latest = await Transaction.latest(for: ProEntitlementPolicy.monthly)
      guard case .verified(let transaction) = latest else { return XCTFail("Unverified trial purchase") }
      XCTAssertEqual(transaction.offerType, .introductory)
      _ = try await self.waitForKind(store, "subscription")
      try session.expireSubscription(productIdentifier: ProEntitlementPolicy.monthly)
      let expired = try await self.waitForKind(store, "free")
      let usedCatalog = try XCTUnwrap(expired["products"] as? [[String: Any]])
      let usedMonthly = try XCTUnwrap(usedCatalog.first { $0["id"] as? String == ProEntitlementPolicy.monthly })
      XCTAssertNil(usedMonthly["trialMonths"])
    }
  }

  @MainActor
  func testLifetimePurchaseRestoreDuplicateProtectionAndRefund() async throws {
    try await withStore { session, store in
      _ = try await self.status(store)
      let result = try await self.call(store, "purchase", ["id": ProEntitlementPolicy.lifetime])
      XCTAssertEqual(result as? String, "success")
      let purchased = try await self.status(store)
      XCTAssertEqual(purchased["kind"] as? String, "lifetime")
      let duplicate = try await self.call(store, "purchase", ["id": ProEntitlementPolicy.lifetime])
      XCTAssertEqual(duplicate as? String, "owned")
      XCTAssertEqual(session.allTransactions().count, 1)
      _ = try await self.call(store, "restore")
      let restored = try await self.status(ProStore())
      XCTAssertEqual(restored["kind"] as? String, "lifetime")
      let transaction = try XCTUnwrap(session.allTransactions().first)
      try session.refundTransaction(identifier: transaction.identifier)
      let refunded = try await self.waitForKind(store, "free")
      XCTAssertEqual(refunded["kind"] as? String, "free")
    }
  }

  @MainActor
  func testMonthlyAndYearlyPurchaseRenewalAndExpiration() async throws {
    for id in [ProEntitlementPolicy.monthly, ProEntitlementPolicy.yearly] {
      try await withStore { session, store in
        _ = try await self.status(store)
        let result = try await self.call(store, "purchase", ["id": id])
        XCTAssertEqual(result as? String, "success")
        let purchased = try await self.status(store)
        XCTAssertEqual(purchased["kind"] as? String, "subscription")
        XCTAssertNotNil(purchased["expiresAt"])
        let duplicate = try await self.call(store, "purchase", ["id": id])
        XCTAssertEqual(duplicate as? String, "owned")
        try session.forceRenewalOfSubscription(productIdentifier: id)
        let renewed = try await self.status(store)
        XCTAssertEqual(renewed["kind"] as? String, "subscription")
        try session.expireSubscription(productIdentifier: id)
        let expired = try await self.waitForKind(store, "free")
        XCTAssertEqual(expired["kind"] as? String, "free")
      }
    }
  }

  @MainActor
  func testAskToBuyDoesNotUnlockUntilApproved() async throws {
    try await withStore { session, store in
      _ = try await self.status(store)
      session.askToBuyEnabled = true
      let result = try await self.call(store, "purchase", ["id": ProEntitlementPolicy.lifetime])
      XCTAssertEqual(result as? String, "pending")
      let pending = try await self.status(store)
      XCTAssertEqual(pending["kind"] as? String, "free")
      let transaction = try XCTUnwrap(session.allTransactions().first)
      try session.approveAskToBuyTransaction(identifier: transaction.identifier)
      let approved = try await self.waitForKind(store, "lifetime")
      XCTAssertEqual(approved["kind"] as? String, "lifetime")
    }
  }
}

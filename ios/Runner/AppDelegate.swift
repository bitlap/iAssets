import UserNotifications
import BackgroundTasks
import Flutter
import UIKit
import Security
import StoreKit
import WidgetKit
import workmanager_apple

// The same tap can arrive via both scene connection and the notification delegate.
// Recurring notifications reuse their identifier, so include the delivery date.
struct NotificationTapRouter {
  private var lastDelivery: (String, Date)?

  mutating func destination(for request: UNNotificationRequest, delivered: Date) -> String? {
    let id = request.identifier
    if let lastDelivery, lastDelivery == (id, delivered) { return nil }
    let destination: String
    if id.hasPrefix(ExploreBridge.prefix) {
      let key = request.content.userInfo["targetKey"] as? String ?? ""
      if id.hasPrefix(ExploreBridge.prefix + "calendar.") {
        destination = "explore:calendar:bls"
      } else if id == ExploreBridge.prefix + "event.research.feed" {
        destination = "explore:feed:" + key
      } else if id == ExploreBridge.prefix + "event.research.reports" {
        destination = "explore:reports:" + key
      } else {
        destination = "explore"
      }
    } else if id.hasPrefix(MaturityNotifications.prefix),
              let dates = request.content.userInfo["dates"] as? String, !dates.isEmpty {
      destination = "income:" + dates
    } else {
      return nil
    }
    lastDelivery = (id, delivered)
    return destination
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
  var flutterEngine: FlutterEngine!
  private var materialChannel: FlutterMethodChannel?

  @objc private func transparencyChanged() {
    materialChannel?.invokeMethod("changed", arguments: UIAccessibility.isReduceTransparencyEnabled)
  }

  private static func bindCloudStorage(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "org.bitlap.assets/icloud", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      StorageCloudBridge.handle(call, result: result)
    }
  }

  private static func bindValuationChannels(to messenger: FlutterBinaryMessenger, background: Bool) {
    let crypto = FlutterMethodChannel(name: "org.bitlap.assets/crypto-storage", binaryMessenger: messenger)
    crypto.setMethodCallHandler { call, result in
      guard !background || call.method == "readConnections" else {
        return result(FlutterMethodNotImplemented)
      }
      CryptoStorage.handle(call, result: result)
    }
    let pro = FlutterMethodChannel(name: "org.bitlap.assets/pro", binaryMessenger: messenger)
    #if IASSETS_SIMULATOR_PRO && targetEnvironment(simulator)
    // Use the same session-only entitlement in foreground and background engines.
    if ProcessInfo.processInfo.environment["IASSETS_STOREKIT"] != "1" {
      pro.setMethodCallHandler { call, result in
        guard call.method == "status" else { return result(FlutterMethodNotImplemented) }
        result([
          "kind": "simulator",
          "appTransactionEnvironment": "simulator",
          "products": [],
        ] as [String: Any])
      }
      return
    }
    #endif
    pro.setMethodCallHandler { call, result in
      guard !background || call.method == "status" else {
        return result(FlutterMethodNotImplemented)
      }
      Task { @MainActor in await ProStore.shared.handle(call, result: result, background: background) }
    }
    if !background { ProStore.shared.observe(channel: pro) }
  }

  private var widgetNavigationChannel: FlutterMethodChannel?
  private var pendingWidgetDestination: String?

  static func widgetDestination(_ url: URL) -> String? {
    guard url.scheme == "iassets" else { return nil }
    if url.host == "assets" { return "assets" }
    guard url.host == "report", let id = url.pathComponents.last,
          id.range(of: #"^report-[0-9]{1,20}-[0-9]{1,20}$"#, options: .regularExpression) != nil,
          url.absoluteString == "iassets://report/\(id)" else { return nil }
    return "explore:task:" + id
  }

  func openWidgetURL(_ url: URL) -> Bool {
    guard let destination = Self.widgetDestination(url) else { return false }
    pendingWidgetDestination = destination
    widgetNavigationChannel?.invokeMethod("openDestination", arguments: destination)
    return true
  }

  private var notificationTaps = NotificationTapRouter()

  @discardableResult
  func openNotification(_ response: UNNotificationResponse) -> Bool {
    let notification = response.notification
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
          let destination = notificationTaps.destination(
            for: notification.request, delivered: notification.date) else { return false }
    pendingWidgetDestination = destination
    widgetNavigationChannel?.invokeMethod("openDestination", arguments: destination)
    return true
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if openNotification(response) {
      completionHandler()
    } else {
      super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if notification.request.identifier.hasPrefix(ExploreBridge.prefix) {
      // Most feed updates arrive while the user is reading the app.
      completionHandler([.banner, .list, .sound])
    } else if notification.request.identifier.hasPrefix(MaturityNotifications.prefix) {
      completionHandler([.banner, .sound])
    } else {
      super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
    }
  }

  override func application(
    _ app: UIApplication, open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if openWidgetURL(url) { return true }
    return super.application(app, open: url, options: options)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 14.0, *) {
      WorkmanagerDebug.setCurrent(LoggingDebugHandler())
    }

    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      if let registrar = registry.registrar(forPlugin: "IASSETSStorageCloudBridge") {
        AppDelegate.bindCloudStorage(to: registrar.messenger())
        AppDelegate.bindValuationChannels(to: registrar.messenger(), background: true)
      }
    }

    if #available(iOS 13.0, *) {
      for (identifier, minutes) in [("profit-snapshot", 10), ("stock-close-history", 60)] {
        BGTaskScheduler.shared.register(
          forTaskWithIdentifier: identifier,
          using: nil
        ) { task in
          if let task = task as? BGAppRefreshTask {
            WorkmanagerPlugin.handlePeriodicTask(
              identifier: identifier,
              task: task,
              earliestBeginInSeconds: Double(minutes * 60)
            )
          }
        }
      }
    }

    flutterEngine = FlutterEngine(name: "assets engine")
    flutterEngine.run()
    ExploreBridge.shared.install(flutterEngine)
    GeneratedPluginRegistrant.register(with: flutterEngine)
    materialChannel = FlutterMethodChannel(
      name: "org.bitlap.assets/material", binaryMessenger: flutterEngine.binaryMessenger)
    materialChannel?.setMethodCallHandler { call, result in
      guard call.method == "read" else { return result(FlutterMethodNotImplemented) }
      result(UIAccessibility.isReduceTransparencyEnabled)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(transparencyChanged),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)

    UNUserNotificationCenter.current().delegate = self
    let reviewChannel = FlutterMethodChannel(
      name: "org.bitlap.assets/review", binaryMessenger: flutterEngine.binaryMessenger)
    reviewChannel.setMethodCallHandler { call, result in
      guard call.method == "request" else { return result(FlutterMethodNotImplemented) }
      Task { @MainActor in
        defer { result(nil) }
        guard UIApplication.shared.applicationState == .active,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil }),
              let root = scene.keyWindow?.rootViewController,
              root.presentedViewController == nil else { return }
        AppStore.requestReview(in: scene)
      }
    }

    let reminderChannel = FlutterMethodChannel(
      name: "org.bitlap.assets/deposit-reminders", binaryMessenger: flutterEngine.binaryMessenger)
    reminderChannel.setMethodCallHandler { call, result in
      Task { @MainActor in await MaturityNotifications.handle(call, result) }
    }

    AppDelegate.bindCloudStorage(to: flutterEngine.binaryMessenger)

    AppDelegate.bindValuationChannels(to: flutterEngine.binaryMessenger, background: false)

    let privacyChannel = FlutterMethodChannel(
      name: "org.bitlap.assets/privacy", binaryMessenger: flutterEngine.binaryMessenger)
    privacyChannel.setMethodCallHandler { call, result in
      let defaults = UserDefaults.standard
      switch call.method {
      case "read":
        result([
          "hideAmounts": defaults.bool(forKey: "privacy.hideAmounts"),
          "biometricLock": defaults.bool(forKey: "privacy.biometricLock")
        ])
      case "setHideAmounts":
        guard let value = call.arguments as? Bool else { result(FlutterMethodNotImplemented); return }
        AssetWidgetSnapshotStore.setPrivacyPreference(AssetWidgetSnapshotStore.hideAmountsKey,
                                                       value: value)
        AssetWidgetSnapshotStore.applyPrivacy()
        WidgetCenter.shared.reloadTimelines(ofKind: AssetWidgetSnapshotStore.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: AssetWidgetSnapshotStore.incomeKind)
        result(nil)
      case "setBiometricLock":
        guard let value = call.arguments as? Bool else { result(FlutterMethodNotImplemented); return }
        AssetWidgetSnapshotStore.setPrivacyPreference(AssetWidgetSnapshotStore.biometricLockKey,
                                                       value: value)
        AssetWidgetSnapshotStore.applyPrivacy()
        WidgetCenter.shared.reloadTimelines(ofKind: AssetWidgetSnapshotStore.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: AssetWidgetSnapshotStore.incomeKind)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    AssetWidgetSnapshotStore.syncEnabledPrivacyPreferences()
    AssetWidgetSnapshotStore.applyPrivacy()
    let widgetChannel = FlutterMethodChannel(
      name: "org.bitlap.assets/widget-snapshot", binaryMessenger: flutterEngine.binaryMessenger)
    widgetChannel.setMethodCallHandler { call, result in
      guard call.method == "publish", let values = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented); return
      }
      do {
        try AssetWidgetSnapshotStore.publish(values)
        WidgetCenter.shared.reloadTimelines(ofKind: AssetWidgetSnapshotStore.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: AssetWidgetSnapshotStore.incomeKind)
        result(nil)
      } catch {
        result(FlutterError(code: "widgetSnapshot", message: "Shared widget storage unavailable", details: nil))
      }
    }

    widgetNavigationChannel = FlutterMethodChannel(
      name: "org.bitlap.assets/widget-navigation", binaryMessenger: flutterEngine.binaryMessenger)
    widgetNavigationChannel?.setMethodCallHandler { [weak self] call, result in
      if call.method == "consumePendingDestination" {
        result(self?.pendingWidgetDestination)
        self?.pendingWidgetDestination = nil
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let window = UIWindow(frame: UIScreen.main.bounds)
    window.rootViewController = FlutterViewController(engine: flutterEngine, nibName: nil, bundle: nil)
    window.makeKeyAndVisible()
    self.window = window

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// 凭证逐连接保存在系统 iCloud 钥匙串；不进入 Documents 或 JSON 备份。
/// 删除保留不含凭证的标记，避免另一台设备的旧本机条目再次迁入。
final class ExchangeCredentialStore {
  typealias Read = (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
  typealias Add = (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
  typealias Update = (CFDictionary, CFDictionary) -> OSStatus
  typealias Delete = (CFDictionary) -> OSStatus
  let read: Read
  let add: Add
  let update: Update
  let delete: Delete
  static let legacyService = "org.bitlap.assets.exchange-connections"
  static let service = legacyService + ".v2"

  init(read: @escaping Read = SecItemCopyMatching,
       add: @escaping Add = SecItemAdd,
       update: @escaping Update = SecItemUpdate,
       delete: @escaping Delete = SecItemDelete) {
    self.read = read; self.add = add; self.update = update; self.delete = delete
  }

  static var legacyQuery: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: legacyService,
     kSecAttrAccount as String: "connections-v1",
     kSecAttrSynchronizable as String: false]
  }

  static func query(_ id: String? = nil, deleted: Bool = false) -> [String: Any] {
    var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service + (deleted ? ".deleted" : ""), kSecAttrSynchronizable as String: true]
    if let id { q[kSecAttrAccount as String] = id }
    return q
  }

  private func check(_ status: OSStatus) throws {
    guard status == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }

  private func valid(_ row: [String: Any]) -> Bool {
    guard let id = row["id"] as? String, !id.isEmpty else { return false }
    if row["deleted"] as? Bool == true { return row.count == 2 }
    return ["exchange", "name", "region", "apiKey", "secret"].allSatisfy { row[$0] is String }
      && ["passphrase", "accountId", "role", "leadMarket"].allSatisfy { row[$0] == nil || row[$0] is String }
      && (row["accountReferences"] == nil || row["accountReferences"] is [String])
  }

  private func readData(_ query: [String: Any]) throws -> Data? {
    var q = query
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = read(q as CFDictionary, &item)
    if status == errSecItemNotFound { return nil }
    try check(status)
    guard let data = item as? Data else { throw CocoaError(.coderReadCorrupt) }
    return data
  }

  private func migrate() throws {
    guard let data = try readData(Self.legacyQuery) else { return }
    guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
          rows.allSatisfy({ valid($0) && $0["deleted"] == nil }),
          Set(rows.compactMap { $0["id"] as? String }).count == rows.count else {
      throw CocoaError(.coderReadCorrupt)
    }
    for row in rows {
      let id = row["id"] as! String
      // 已同步的修改或删除优先；部分迁移失败时保留旧条目供下次重试。
      if try readData(Self.query(id, deleted: true)) == nil,
         try readData(Self.query(id)) == nil {
        var q = Self.query(id)
        q[kSecValueData as String] = try JSONSerialization.data(withJSONObject: row)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let status = add(q as CFDictionary, nil)
        if status != errSecDuplicateItem { try check(status) }
      }
    }
    let status = delete(Self.legacyQuery as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }

  private func records(deleted: Bool = false) throws -> [[String: Any]] {
    var q = Self.query(deleted: deleted)
    q[kSecReturnData as String] = true
    q[kSecReturnAttributes as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitAll
    var item: CFTypeRef?
    let status = read(q as CFDictionary, &item)
    if status == errSecItemNotFound { return [] }
    try check(status)
    guard let items = item as? [[String: Any]] else { throw CocoaError(.coderReadCorrupt) }
    return try items.map { item in
      guard let data = item[kSecValueData as String] as? Data,
            let row = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            valid(row), row["id"] as? String == item[kSecAttrAccount as String] as? String,
            (row["deleted"] as? Bool == true) == deleted else {
        throw CocoaError(.coderReadCorrupt)
      }
      return row
    }
  }

  func connections() throws -> String {
    try migrate()
    // 删除标记独立保存；迟到的旧设备迁移不能覆盖删除意图。
    let removed = Set(try records(deleted: true).compactMap { $0["id"] as? String })
    let active = try records()
    for row in active where removed.contains(row["id"] as! String) {
      let status = delete(Self.query(row["id"] as? String) as CFDictionary)
      if status != errSecItemNotFound { try check(status) }
    }
    var rows = active.filter { !removed.contains($0["id"] as! String) }
    rows.sort { ($0["id"] as! String) < ($1["id"] as! String) }
    return String(decoding: try JSONSerialization.data(withJSONObject: rows), as: UTF8.self)
  }

  private func write(_ id: String, _ row: [String: Any], deleted: Bool = false) throws {
    guard valid(row), row["id"] as? String == id else { throw CocoaError(.coderInvalidValue) }
    let q = Self.query(id, deleted: deleted)
    let attrs: [String: Any] = [kSecValueData as String: try JSONSerialization.data(withJSONObject: row),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked]
    var status = update(q as CFDictionary, attrs as CFDictionary)
    if status == errSecItemNotFound {
      status = add(q.merging(attrs) { _, new in new } as CFDictionary, nil)
      if status == errSecDuplicateItem { status = update(q as CFDictionary, attrs as CFDictionary) }
    }
    try check(status)
  }

  func save(_ id: String, value: String) throws {
    guard let data = value.data(using: .utf8),
          let row = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          row["deleted"] == nil else { throw CocoaError(.coderInvalidValue) }
    try migrate()
    guard try readData(Self.query(id, deleted: true)) == nil else { throw CocoaError(.coderInvalidValue) }
    try write(id, row)
  }

  func remove(_ ids: [String]) throws {
    guard ids.allSatisfy({ !$0.isEmpty }) else { throw CocoaError(.coderInvalidValue) }
    try migrate()
    for id in ids {
      try write(id, ["id": id, "deleted": true], deleted: true)
      let status = delete(Self.query(id) as CFDictionary)
      if status != errSecItemNotFound { try check(status) }
    }
  }
}

private enum CryptoStorage {
  static let store = ExchangeCredentialStore()

  static func handle(_ call: FlutterMethodCall, result: FlutterResult) {
    do {
      switch call.method {
      case "readConnections":
        result(try store.connections())
      case "saveConnection":
        guard let args = call.arguments as? [String: String], let id = args["id"], let value = args["value"] else {
          result(FlutterError(code: "arguments", message: nil, details: nil)); return
        }
        try store.save(id, value: value)
        result(nil)
      case "removeConnections":
        guard let ids = call.arguments as? [String] else {
          result(FlutterError(code: "arguments", message: nil, details: nil)); return
        }
        try store.remove(ids)
        result(nil)
      case "clearLegacyCache":
        let url = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                             appropriateFor: nil, create: false)
          .appendingPathComponent("exchange-snapshot-v1.json")
        if FileManager.default.fileExists(atPath: url.path) {
          try FileManager.default.removeItem(at: url)
        }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "storage", message: "Local storage unavailable", details: nil))
    }
  }
}

/// StoreKit 适配器与原生单元测试共用的纯资格判断规则。
/// 调用方必须先检查 VerificationResult，再传入已验证的信息。
enum ProEntitlementPolicy {
  static let monthly = "org.bitlap.assets.pro.subscription.monthly"
  static let yearly = "org.bitlap.assets.pro.subscription.yearly"
  static let lifetime = "org.bitlap.assets.pro.lifetime"
  static let ids: Set<String> = [monthly, yearly, lifetime]

  static func grantsLegacy(bundleID: String, expectedBundleID: String?,
                           environment: AppStore.Environment, originalPurchaseDate: Date,
                           cutoff: Date?) -> Bool {
    guard let cutoff, bundleID == expectedBundleID, environment == .production else { return false }
    return originalPurchaseDate < cutoff
  }

  static func grantsLifetime(productID: String, productType: Product.ProductType,
                             revoked: Bool, upgraded: Bool) -> Bool {
    productID == lifetime && productType == .nonConsumable && !revoked && !upgraded
  }

  static func subscriptionExpiry(productID: String, productType: Product.ProductType,
                                 revoked: Bool, upgraded: Bool, expiration: Date?,
                                 now: Date) -> Date? {
    guard productID == monthly || productID == yearly,
          productType == .autoRenewable, !revoked, !upgraded,
          let expiration, expiration > now else { return nil }
    return expiration
  }

  static func kind(legacy: Bool, lifetime: Bool, expiry: Date?, now: Date) -> String {
    if legacy { return "legacy" }
    if lifetime { return "lifetime" }
    return expiry.map { $0 > now } == true ? "subscription" : "free"
  }
}

/// 付费权益由 StoreKit 管理并验证，导入的备份不能授予 Pro。
/// 已安装应用或已有数据文件也不能作为付费凭据。
@MainActor
final class ProStore {
  static let shared = ProStore()
  private let monthly = ProEntitlementPolicy.monthly
  private let yearly = ProEntitlementPolicy.yearly
  private let lifetime = ProEntitlementPolicy.lifetime
  private var ids: Set<String> { ProEntitlementPolicy.ids }
  private var products: [Product] = []
  private var productsLoadedAt: Date?
  private var cutoff: Date?
  private var observer: Task<Void, Never>?
  private var channel: FlutterMethodChannel?
  private var purchasing = false

  func observe(channel: FlutterMethodChannel) {
    self.channel = channel
    guard observer == nil else { return }
    observer = Task { [weak self] in
      for await verification in Transaction.updates {
        guard let self, case .verified(let transaction) = verification,
              self.ids.contains(transaction.productID) else { continue }
        await transaction.finish()
        self.channel?.invokeMethod("changed", arguments: nil)
      }
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult, background: Bool) async {
    do {
      switch call.method {
      case "status":
        let args = call.arguments as? [String: Any]
        if !background && args?["refreshProducts"] as? Bool == true { productsLoadedAt = nil }
        let formatter = ISO8601DateFormatter()
        let raw = args?["legacyCutoff"] as? String ?? ""
        cutoff = formatter.date(from: raw)
        if cutoff == nil {
          formatter.formatOptions.insert(.withFractionalSeconds)
          cutoff = formatter.date(from: raw)
        }
        result(await status())
      case "restore":
        try await AppStore.sync()
        if #available(iOS 16.0, *) { _ = try await AppTransaction.refresh() }
        result(nil)
      case "purchase":
        guard !purchasing, cutoff != nil,
              let args = call.arguments as? [String: Any],
              let id = args["id"] as? String, ids.contains(id) else {
          result("unavailable"); return
        }
        purchasing = true
        defer { purchasing = false }
        productsLoadedAt = nil
        let current = await status()
        guard current["legacyVerified"] as? Bool == true else {
          result("unavailable"); return
        }
        let kind = current["kind"] as? String
        if kind == "legacy" || kind == "lifetime" ||
            (kind == "subscription" && id != lifetime) {
          result("owned"); return
        }
        guard let catalog = current["products"] as? [[String: Any]],
              catalog.contains(where: { $0["id"] as? String == id }),
              let product = products.first(where: { $0.id == id }) else {
          result("unavailable"); return
        }
        switch try await product.purchase() {
        case .success(let verification):
          guard case .verified(let transaction) = verification else {
            result(FlutterError(code: "verification", message: "Purchase could not be verified", details: nil))
            return
          }
          await transaction.finish()
          result("success")
        case .pending: result("pending")
        case .userCancelled: result("cancelled")
        @unknown default: result("unavailable")
        }
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "storekit", message: "App Store request failed", details: nil))
    }
  }

  private func status() async -> [String: Any] {
    var kind = "free"
    var expiry: Date?
    let now = Date()
    var legacyVerified = false
    var appTransactionEnvironment = "unknown"
    if #available(iOS 16.0, *), let cutoff {
      if let verification = try? await AppTransaction.shared,
         case .verified(let app) = verification,
         app.bundleID == Bundle.main.bundleIdentifier {
        legacyVerified = true
        appTransactionEnvironment = app.environment == .production ? "production" : "testing"
        // 沙盒获取日期是模拟数据，不得据此授予老用户永久 Pro。
        if ProEntitlementPolicy.grantsLegacy(
          bundleID: app.bundleID, expectedBundleID: Bundle.main.bundleIdentifier,
          environment: app.environment, originalPurchaseDate: app.originalPurchaseDate,
          cutoff: cutoff) {
          kind = "legacy"
        }
      }
    }
    var ownsLifetime = false
    for await verification in Transaction.currentEntitlements {
      guard case .verified(let transaction) = verification,
            ids.contains(transaction.productID), transaction.revocationDate == nil,
            !transaction.isUpgraded else { continue }
      if ProEntitlementPolicy.grantsLifetime(
        productID: transaction.productID, productType: transaction.productType,
        revoked: transaction.revocationDate != nil, upgraded: transaction.isUpgraded) {
        ownsLifetime = true
      } else if let date = ProEntitlementPolicy.subscriptionExpiry(
        productID: transaction.productID, productType: transaction.productType,
        revoked: transaction.revocationDate != nil, upgraded: transaction.isUpgraded,
        expiration: transaction.expirationDate, now: now) {
        expiry = max(expiry ?? date, date)
      }
    }
    // 商品目录获取失败时，不得丢弃本地已验证的付费权益。
    var catalogAvailable = true
    if productsLoadedAt == nil || now.timeIntervalSince(productsLoadedAt!) >= 60 {
      if let loaded = try? await Product.products(for: ids) {
        products = loaded
        productsLoadedAt = now
      } else {
        catalogAvailable = false
      }
    }
    var willAutoRenew: Bool?
    if let subscription = products.first(where: { $0.id == monthly || $0.id == yearly })?.subscription,
       let statuses = try? await subscription.status {
      for state in statuses {
        if case .verified(let transaction) = state.transaction,
           ids.contains(transaction.productID), transaction.revocationDate == nil,
           !transaction.isUpgraded, (transaction.expirationDate ?? .distantPast) > now,
           case .verified(let renewal) = state.renewalInfo {
          willAutoRenew = renewal.willAutoRenew
        }
        guard state.state == .inGracePeriod else { continue }
        guard case .verified(let transaction) = state.transaction,
              ids.contains(transaction.productID), transaction.revocationDate == nil,
              !transaction.isUpgraded,
              case .verified(let renewal) = state.renewalInfo,
              let date = ProEntitlementPolicy.subscriptionExpiry(
                productID: transaction.productID, productType: transaction.productType,
                revoked: transaction.revocationDate != nil, upgraded: transaction.isUpgraded,
                expiration: renewal.gracePeriodExpirationDate, now: now) else { continue }
        expiry = max(expiry ?? date, date)
      }
    }
    kind = ProEntitlementPolicy.kind(legacy: kind == "legacy", lifetime: ownsLifetime,
                                     expiry: expiry, now: now)
    var catalog: [[String: Any]] = []
    if catalogAvailable {
      for product in products {
        var row: [String: Any] = ["id": product.id, "price": product.displayPrice,
          "amount": NSDecimalNumber(decimal: product.price), "currency": product.priceFormatStyle.currencyCode]
        if product.id == monthly, let subscription = product.subscription,
           let offer = subscription.introductoryOffer, offer.paymentMode == .freeTrial,
           offer.period.unit == .month, offer.period.value == 1, offer.periodCount == 1,
           await subscription.isEligibleForIntroOffer {
          row["trialMonths"] = 1
          row["trialPrice"] = offer.displayPrice
        }
        catalog.append(row)
      }
    }
    var value: [String: Any] = [
      "kind": kind, "legacyVerified": legacyVerified,
      "appTransactionEnvironment": appTransactionEnvironment,
      "products": catalog
    ]
    if let willAutoRenew { value["willAutoRenew"] = willAutoRenew }
    if let expiry { value["expiresAt"] = ISO8601DateFormatter().string(from: expiry) }
    return value
  }
}


/// Documents 同步仅处理受控文件；耗时下载和文件协调均不占用主线程。
enum StorageCloudBridge {
  static let names = ["stock_state.json", "asset_sync_state.json", "settings_sync_state.json", "profit_sync_state.json", "portfolio_history.json", "research_sync_state.json"]
  static let legacyNames = ["stocks.json", "records.json", "dividend_records.json", "assets.json", "asset_state.json", "settings.json", "profit_history_daily.json", "profit_history_intraday.json", "today_baseline.json"]
  static let queue = DispatchQueue(label: "org.bitlap.assets.cloud-files", qos: .utility)

  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard ["getContainerUrl", "prepareSync", "getSyncDeviceIdentity", "getSyncAccountIdentity", "writeReplica", "readReplica"].contains(call.method) else {
      result(FlutterMethodNotImplemented)
      return
    }
    queue.async {
      do {
        let value: Any?
        if call.method == "getSyncAccountIdentity" {
          value = try accountIdentity()
        } else if call.method == "getSyncDeviceIdentity" {
          value = try deviceIdentity()
        } else if let root = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents", isDirectory: true) {
          try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
          switch call.method {
          case "getContainerUrl": value = root.path
          case "prepareSync": value = try prepare(root)
          case "writeReplica":
            guard let args = call.arguments as? [String: String], let name = args["name"],
              let device = args["device"], let content = args["content"]
            else { throw NSError(domain: "StorageSync", code: 1) }
            guard let expected = args["account"] else { throw SyncAccountError.changed }
            try writeReplica(root: root, name: name, device: device, content: content, expectedAccount: expected)
            value = true
          case "readReplica":
            guard let args = call.arguments as? [String: String], let name = args["name"],
              let leaf = args["leaf"], let account = args["account"] else { throw SyncAccountError.changed }
            value = try readReplica(root: root, name: name, leaf: leaf, expectedAccount: account)
          default: value = nil
          }
        } else {
          // An unconfigured device can value its local ledger. A device with
          // an established sync account must wait until its replica is available.
          if call.method == "getContainerUrl" && FileManager.default.ubiquityIdentityToken == nil {
            DispatchQueue.main.async {
              result(FlutterError(code: "cloud_not_configured", message: nil, details: nil))
            }
            return
          }
          if call.method == "getContainerUrl" { value = nil }
          else { throw NSError(domain: "StorageSync", code: 2) }
        }
        DispatchQueue.main.async { result(value) }
      } catch SyncAccountError.changed {
        DispatchQueue.main.async { result(FlutterError(code: "cloud_account_changed", message: nil, details: nil)) }
      } catch {
        DispatchQueue.main.async { result(FlutterError(code: "cloud_unavailable", message: nil, details: nil)) }
      }
    }
  }

  enum SyncAccountError: Error { case changed }
  static func accountIdentity() throws -> String? {
    let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return try accountIdentity(token: FileManager.default.ubiquityIdentityToken,
      at: support.appendingPathComponent("iAssetsSync/sync_account_identity.plist"))
  }

  /// Apple 的身份令牌是 opaque NSCoding 对象，按 isEqual 比较而非比较归档字节。
  /// 原令牌仅留在本机，不经 Flutter、iCloud 或备份导出。
  static func accountIdentity(token: (any NSCoding & NSCopying & NSObjectProtocol)?, at file: URL) throws -> String? {
    guard let token else { return nil }
    if FileManager.default.fileExists(atPath: file.path) {
      let data = try Data(contentsOf: file)
      guard let saved = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
        let archive = saved["token"] as? Data, let id = saved["id"] as? String, UUID(uuidString: id) != nil
      else { throw NSError(domain: "StorageSync", code: 3) }
      let decoder = try NSKeyedUnarchiver(forReadingFrom: archive)
      decoder.requiresSecureCoding = false // ubiquityIdentityToken 仅保证 NSCoding。
      defer { decoder.finishDecoding() }
      guard let previous = decoder.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSObjectProtocol
      else { throw NSError(domain: "StorageSync", code: 3) }
      if token.isEqual(previous) { return id }
    }
    var folder = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var excluded = URLResourceValues(); excluded.isExcludedFromBackup = true
    try folder.setResourceValues(excluded)
    let id = UUID().uuidString
    let archive = try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
    let data = try PropertyListSerialization.data(fromPropertyList: ["id": id, "token": archive], format: .binary, options: 0)
    try data.write(to: file, options: .atomic)
    return id
  }
  static func checkAccount(_ expected: String?, identity: () throws -> String? = accountIdentity) throws {
    if let expected, try identity() != expected { throw SyncAccountError.changed }
  }
  static func readReplica(root: URL, name: String, leaf: String, expectedAccount: String,
    identity: () throws -> String? = accountIdentity) throws -> String {
    try checkAccount(expectedAccount, identity: identity)
    let clean = leaf.hasSuffix(".icloud") ? String(leaf.dropFirst(leaf.hasPrefix(".") ? 1 : 0).dropLast(7)) : leaf
    let url: URL
    if legacyNames.contains(name), leaf == name {
      url = root.appendingPathComponent(name)
    } else if names.contains(name), clean.range(of: "^[a-zA-Z0-9_-]{16,80}\\.json$", options: .regularExpression) != nil {
      url = root.appendingPathComponent(name + ".replicas").appendingPathComponent(clean)
    } else { throw NSError(domain: "StorageSync", code: 1) }
    var coordinationError: NSError?, failure: Error?, content: String?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { location in
      do {
        try checkAccount(expectedAccount, identity: identity)
        content = try String(contentsOf: location, encoding: .utf8)
        try checkAccount(expectedAccount, identity: identity)
      } catch { failure = error }
    }
    if let error = coordinationError { throw error }
    if let error = failure { throw error }
    guard let content else { throw NSError(domain: "StorageSync", code: 2) }
    return content
  }

  static func writeReplica(root: URL, name: String, device: String, content: String,
    expectedAccount: String? = nil, identity: () throws -> String? = accountIdentity) throws {
    try checkAccount(expectedAccount, identity: identity)
    guard names.contains(name), device.range(of: "^[a-zA-Z0-9_-]{16,80}$", options: .regularExpression) != nil,
      let data = content.data(using: .utf8),
      (try JSONSerialization.jsonObject(with: data)) is [String: Any]
    else { throw NSError(domain: "StorageSync", code: 1) }
    let folder = root.appendingPathComponent(name + ".replicas", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let destination = folder.appendingPathComponent(device + ".json")
    var coordinationError: NSError?
    var writeError: Error?
    NSFileCoordinator().coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { url in
      do {
        try checkAccount(expectedAccount, identity: identity)
        try data.write(to: url, options: .atomic)
      } catch { writeError = error }
    }
    if let error = coordinationError { throw error }
    if let error = writeError { throw error }
  }

  static func deviceIdentity(
    read: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemCopyMatching,
    add: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemAdd,
    installation: () throws -> String = installationIdentity
  ) throws -> String {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "org.bitlap.assets.sync-device",
      kSecAttrAccount as String: "replica",
    ]
    var item: CFTypeRef?
    let status = read(query.merging([
      kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
    ]) { _, new in new } as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data,
      let id = String(data: data, encoding: .utf8), UUID(uuidString: id) != nil { return try id + "_" + installation() }
    guard status == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    let id = UUID().uuidString
    let added = add(query.merging([
      kSecValueData as String: Data(id.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      kSecAttrSynchronizable as String: false,
    ]) { _, new in new } as CFDictionary, nil)
    guard added == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(added)) }
    return try id + "_" + installation()
  }

  static func installationIdentity() throws -> String {
    let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("iAssetsSync", isDirectory: true)
    return try installationIdentity(at: root)
  }

  static func installationIdentity(at root: URL) throws -> String {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    var file = root.appendingPathComponent("sync_installation.id")
    let existing = try? String(contentsOf: file, encoding: .utf8)
    let id = existing.flatMap { UUID(uuidString: $0) }?.uuidString ?? UUID().uuidString
    if existing != id { try Data(id.utf8).write(to: file, options: .atomic) }
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try file.setResourceValues(values)
    return id
  }

  static func prepare(_ root: URL) throws -> [String: Any] {
    let fm = FileManager.default
    var pending = false
    let folders = [root] + names.map { root.appendingPathComponent($0 + ".replicas", isDirectory: true) }
    for folder in folders where fm.fileExists(atPath: folder.path) {
      for entry in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]) {
        let leaf = entry.lastPathComponent
        let placeholder = leaf.hasPrefix(".") && leaf.hasSuffix(".icloud")
        let logicalName = placeholder ? String(leaf.dropFirst().dropLast(7)) : leaf
        guard logicalName.hasSuffix(".json"), folder != root || legacyNames.contains(logicalName) else { continue }
        let url = folder.appendingPathComponent(logicalName)
        if placeholder { try fm.startDownloadingUbiquitousItem(at: url); pending = true; continue }
        let values = try url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current {
          try fm.startDownloadingUbiquitousItem(at: url)
          pending = true
        }
      }
    }
    return ["protocol": 1, "pending": pending]
  }
}

/// Local reminders carry maturity dates and opaque keys, never balances or account names.
private enum MaturityNotifications {
  static let prefix = "iAssets.maturity."
  private static let key = "deposit.reminders.v1"

  @MainActor static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) async {
    let center = UNUserNotificationCenter.current()
    do {
      switch call.method {
      case "read":
        result(UserDefaults.standard.string(forKey: key))
      case "write":
        guard let value = call.arguments as? String else { throw CocoaError(.coderInvalidValue) }
        UserDefaults.standard.set(value, forKey: key)
        result(nil)
      case "authorized":
        let status = await center.notificationSettings().authorizationStatus
        result(status == .authorized || status == .provisional || status == .ephemeral)
      case "request":
        let status = await center.notificationSettings().authorizationStatus
        guard status == .notDetermined else {
          result(status == .denied ? nil : true)
          return
        }
        result(try await center.requestAuthorization(options: [.alert, .sound, .badge]))
      case "settings":
        result(await UIApplication.shared.open(URL(string: UIApplication.openNotificationSettingsURLString)!))
      case "economic":
        guard let rows = call.arguments as? [[String: String]], rows.count <= 12 else {
          throw CocoaError(.coderInvalidValue)
        }
        let scope = ExploreBridge.prefix + "calendar."
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix(scope) }
        let capacity = max(0, 64 - pending.count + old.count)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var keep = Set<String>()
        for row in rows.prefix(capacity) {
          guard let key = row["event"], let value = row["time"], let ms = Double(value),
                let title = row["title"], let body = row["body"] else { throw CocoaError(.coderInvalidValue) }
          let date = Date(timeIntervalSince1970: ms / 1000)
          if date <= Date() { continue }
          let id = scope + key
          keep.insert(id)
          let content = UNMutableNotificationContent()
          content.title = title
          content.body = body
          content.sound = .default
          let components = calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
          let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
          try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
        center.removePendingNotificationRequests(withIdentifiers: old.filter { !keep.contains($0) })
        result(nil)
      case "schedule":
        guard let rows = call.arguments as? [[String: String]] else { throw CocoaError(.coderInvalidValue) }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        var requests = [UNNotificationRequest]()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS"
        for row in rows {
          guard let time = row["time"], let date = formatter.date(from: time),
            let body = row["body"], let dates = row["dates"] else { throw CocoaError(.coderInvalidValue) }
          if date <= Date() { continue }
          let content = UNMutableNotificationContent()
          content.title = "iAssets"
          content.body = body
          content.sound = .default
          content.userInfo = ["dates": dates]
          var components = formatter.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
          components.calendar = Calendar(identifier: .gregorian)
          let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
          let id = prefix + time
          requests.append(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
        let keep = Set(requests.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: old.filter { !keep.contains($0) })
        for request in requests { try await center.add(request) }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "maturity", message: error.localizedDescription, details: nil))
    }
  }
}

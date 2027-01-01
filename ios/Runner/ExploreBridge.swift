import ActivityKit
import BackgroundTasks
import Flutter
import UIKit
import Security
import UserNotifications
#if canImport(Translation)
import NaturalLanguage
import Translation
import SwiftUI

@available(iOS 26.0, *)
private struct ReadingLanguageSetup: View {
  let source: Locale.Language
  let target: Locale.Language
  let cancel: String
  let finish: @MainActor (String) -> Void

  var body: some View {
    VStack(spacing: 20) {
      ProgressView()
      Button(cancel, role: .cancel) { finish("cancelled") }
    }
    .padding(32)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    .translationTask(source: source, target: target) { session in
      do {
        try await session.prepareTranslation()
        finish("ready")
      } catch {
        finish(Task.isCancelled ? "cancelled" : "unavailable")
      }
    }
  }
}

#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

/// ActivityKit owns presentation only. Model calls and cache writes stay in Dart.
@available(iOS 16.2, *)
@MainActor
private final class ReportActivities {
  static let shared = ReportActivities()
  private var activities: [String: Activity<ReportActivity>] = [:]
  private var updates: [String: Task<Void, Never>] = [:]

  func removeOrphans() {
    for activity in Activity<ReportActivity>.activities where activities[activity.attributes.requestID] == nil {
      Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
  }

  func start(_ attributes: ReportActivity, _ stage: String) -> Bool {
    guard ActivityAuthorizationInfo().areActivitiesEnabled,
          activities[attributes.requestID] == nil else { return false }
    let state = ReportActivity.ContentState(units: 0, stage: stage)
    do {
      let activity = try Activity.request(attributes: attributes,
        content: ActivityContent(state: state, staleDate: nil), pushType: nil)
      activities[attributes.requestID] = activity
      return true
    } catch {
      return false
    }
  }

  func update(_ id: String, units: Int, stage: String) {
    guard let activity = activities[id] else { return }
    let state = ReportActivity.ContentState(units: min(999, max(0, units)), stage: stage)
    updates[id]?.cancel()
    updates[id] = Task {
      guard !Task.isCancelled else { return }
      await activity.update(ActivityContent(state: state, staleDate: nil))
    }
  }

  private var results: [String: Task<Void, Never>] = [:]

  func showResult(_ id: String, success: Bool, message: String,
                  release: @escaping @MainActor () -> Void) -> Bool {
    guard !message.isEmpty, let activity = activities.removeValue(forKey: id) else { return false }
    let pending = updates.removeValue(forKey: id)
    pending?.cancel()
    let state = ReportActivity.ContentState(units: success ? 1000 : 0, stage: message, succeeded: success)
    let content = ActivityContent(state: state, staleDate: nil)
    let deadline = Date().addingTimeInterval(success ? 5 : 8)
    // Ending removes the island immediately. Briefly keep it active without
    // blocking Dart or sending an alert. On lease expiry only the lock screen remains.
    results[id] = Task { @MainActor in
      defer {
        results.removeValue(forKey: id)
        release()
      }
      await pending?.value
      if !Task.isCancelled && UIApplication.shared.backgroundTimeRemaining > deadline.timeIntervalSinceNow + 2 {
        await activity.update(content)
        let remaining = min(8, max(0, deadline.timeIntervalSinceNow))
        try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
      }
      await activity.end(content, dismissalPolicy: deadline > Date() ? .after(deadline) : .immediate)
    }
    return true
  }

  func expireResult(_ id: String) {
    results[id]?.cancel()
  }

  func finish(_ id: String) async {
    guard let activity = activities.removeValue(forKey: id) else { return }
    updates.removeValue(forKey: id)?.cancel()
    await activity.end(nil, dismissalPolicy: .immediate)
  }
}

/// Register a bounded set of concrete identifiers once. A late scheduler callback
/// belongs to its original slot until delivered, never to the next report.
@available(iOS 26.0, *)
@MainActor
final class ContinuedReports {
  static let shared = ContinuedReports()

  private final class Job {
    let id: String
    var units: Int64 = 0
    var task: BGContinuedProcessingTask?
    var finished: Bool?
    let title: String
    let locale: Locale
    var subtitle: String
    var displayedSubtitle: String
    var displayedPercent = 0
    init(_ id: String, title: String, subtitle: String, locale: Locale) {
      self.subtitle = subtitle
      self.displayedSubtitle = subtitle
      self.id = id
      self.title = title
      self.locale = locale
    }
  }

  private var slots: [String] = []
  private var jobs: [String: Job] = [:]
  private var onStop: ((String) -> Void)?

  func install(onStop: @escaping (String) -> Void) {
    self.onStop = onStop
    guard slots.isEmpty, let bundle = Bundle.main.bundleIdentifier else { return }
    for index in 0..<4 {
      let slot = "\(bundle).report.\(index)"
      let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: slot, using: .main) { [weak self] task in
        MainActor.assumeIsolated {
          guard let self, let task = task as? BGContinuedProcessingTask,
                let job = self.jobs[slot] else {
            task.setTaskCompleted(success: false)
            return
          }
          job.task = task
          task.progress.totalUnitCount = 1000
          if let success = job.finished {
            self.complete(slot, job, success)
            return
          }
          let stop: @Sendable () -> Void = { [weak self, weak task] in
            Task { @MainActor in
              guard let self, let task, let current = self.jobs[slot], current.task === task else { return }
              self.complete(slot, current, false)
              self.onStop?(current.id)
            }
          }
          task.expirationHandler = stop
          task.progress.cancellationHandler = stop
          self.publish(job)
        }
      }
      if registered { slots.append(slot) }
    }
  }

  static func progressTitle(_ title: String, percent: Int, locale: Locale) -> String {
    let value = (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    return "\(title) · \(value)"
  }

  // The system chooses the final layout. Drop whole trailing metrics before
  // they crowd the stage or batch counter on a narrow, stacked activity.
  static func compactSubtitle(_ text: String) -> String {
    let font = UIFont.preferredFont(forTextStyle: .footnote)
    var result = text
    while let separator = result.range(of: " · ", options: .backwards),
          (result as NSString).size(withAttributes: [.font: font]).width > 196 {
      result = String(result[..<separator.lowerBound])
    }
    return result
  }

  static func request(identifier: String, title: String, subtitle: String, locale: Locale) -> BGContinuedProcessingTaskRequest {
    let initial = progressTitle(title, percent: 0, locale: locale)
    let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: initial, subtitle: subtitle)
    // No queued replay: the existing Dart pipeline is the sole owner of work.
    request.strategy = .fail
    return request
  }

  func begin(_ id: String, title: String, subtitle: String, locale: Locale) -> Bool {
    guard let slot = slots.first(where: { jobs[$0] == nil }) else { return false }
    let request = Self.request(identifier: slot, title: title, subtitle: subtitle, locale: locale)
    jobs[slot] = Job(id, title: title, subtitle: subtitle, locale: locale)
    do {
      try BGTaskScheduler.shared.submit(request)
      return true
    } catch {
      jobs.removeValue(forKey: slot)
      return false
    }
  }

  func update(_ id: String, _ units: Int64, subtitle: String) {
    guard let job = jobs.values.first(where: { $0.id == id }), job.finished == nil else { return }
    job.units = max(job.units, min(999, units))
    job.subtitle = Self.compactSubtitle(subtitle)
    publish(job)
  }

  private func publish(_ job: Job) {
    guard let task = job.task else { return }
    let percent = Int(job.units / 10)
    if job.displayedPercent != percent || job.displayedSubtitle != job.subtitle {
      job.displayedSubtitle = job.subtitle
      job.displayedPercent = percent
      task.updateTitle(Self.progressTitle(job.title, percent: percent, locale: job.locale), subtitle: job.subtitle)
    }
    task.progress.completedUnitCount = job.units
  }

  func finish(_ id: String, success: Bool, subtitle: String?) {
    guard let (slot, job) = jobs.first(where: { $0.value.id == id }), job.finished == nil else { return }
    if let subtitle, !subtitle.isEmpty { job.subtitle = subtitle }
    complete(slot, job, success)
  }

  private func complete(_ slot: String, _ job: Job, _ success: Bool) {
    job.finished = success
    guard let task = job.task else { return }
    jobs.removeValue(forKey: slot)
    task.expirationHandler = nil
    task.progress.cancellationHandler = nil
    if success { job.units = 1000 }
    publish(job)
    task.setTaskCompleted(success: success)
  }
}

extension UserDefaults {
  private static let progressModeKey = "explore.systemReportProgress"

  var usesSystemReportProgress: Bool {
    get { object(forKey: Self.progressModeKey) as? Bool ?? true }
    set { set(newValue, forKey: Self.progressModeKey) }
  }
}

@MainActor
final class ExploreBridge {
  static let prefix = "iAssets.explore."
  static let shared = ExploreBridge()
  private let identifier = "explore-refresh"
  private let hoursKey = "explore.refreshHours"
  private var channel: FlutterMethodChannel?
  private var pending: BGAppRefreshTask?
  private var ready = false
  private var running = false
  private var manualReports: [String: UIBackgroundTaskIdentifier] = [:]

  private func endManualReport(_ id: String) {
    guard let task = manualReports.removeValue(forKey: id) else { return }
    UIApplication.shared.endBackgroundTask(task)
  }

  private func beginManualReport(_ id: String = UUID().uuidString) -> String? {
    let task = UIApplication.shared.beginBackgroundTask(withName: "Manual research report") { [weak self] in
      MainActor.assumeIsolated {
        if #available(iOS 16.2, *) { ReportActivities.shared.expireResult(id) }
        self?.endManualReport(id)
      }
    }
    guard task != .invalid else { return nil }
    manualReports[id] = task
    return id
  }

  func install(_ engine: FlutterEngine) {
    let channel = FlutterMethodChannel(name: "org.bitlap.assets/explore",
                                       binaryMessenger: engine.binaryMessenger)
    self.channel = channel
    if #available(iOS 16.2, *) { ReportActivities.shared.removeOrphans() }
    if #available(iOS 17.0, *) {
      CancelReportIntent.stop = { [weak self] id in
        self?.channel?.invokeMethod("manualReportStopped", arguments: id)
        Task { @MainActor in
          await ReportActivities.shared.finish(id)
          self?.endManualReport(id)
        }
      }
    }
    if #available(iOS 26.0, *) {
      ContinuedReports.shared.install { [weak self] id in
        self?.channel?.invokeMethod("manualReportStopped", arguments: id)
      }
    }
    channel.setMethodCallHandler { [weak self] call, result in
      Task { @MainActor in
        guard let self else { return result(FlutterMethodNotImplemented) }
        do { try await self.handle(call, result) }
        catch { result(FlutterError(code: "explore", message: "Unavailable", details: nil)) }
      }
    }
    BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [self] task in
      Task { @MainActor in
        guard let refresh = task as? BGAppRefreshTask, self.pending == nil else {
          task.setTaskCompleted(success: false)
          return
        }
        self.pending = refresh
        refresh.expirationHandler = { [weak self, weak refresh] in
          Task { @MainActor in
            guard let self, let refresh, self.pending === refresh else { return }
            self.channel?.invokeMethod("expired", arguments: nil)
            self.finish(refresh, false)
          }
        }
        try? self.scheduleNext()
        self.startIfReady()
      }
    }
  }

  private func startIfReady() {
    guard ready, !running, let task = pending else { return }
    running = true
    channel?.invokeMethod("refresh", arguments: nil) { response in
      self.finish(task, response as? Bool == true)
    }
  }

  private func finish(_ task: BGAppRefreshTask, _ success: Bool) {
    guard pending === task else { return }
    pending = nil
    running = false
    task.expirationHandler = nil
    task.setTaskCompleted(success: success)
  }

  private func scheduleNext() throws {
    let hours = UserDefaults.standard.integer(forKey: hoursKey)
    guard hours > 0 else {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
      return
    }
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: Double(hours) * 3600)
    try BGTaskScheduler.shared.submit(request)
  }

  #if canImport(Translation)
  @available(iOS 26.0, *)
  static func readingLanguage(_ tag: String, supported: [Locale.Language] = []) -> Locale.Language {
    let locale = Locale.Language(identifier: tag)
    // Use Apple's exact pair identifiers where possible. Never cross scripts
    // when falling back from the app's regional locale.
    if let exact = supported.first(where: { $0.minimalIdentifier == locale.minimalIdentifier }) {
      return exact
    }
    if let match = supported.first(where: {
      $0.languageCode == locale.languageCode && $0.script == locale.script
    }) {
      return match
    }
    if locale.languageCode?.identifier == "zh" {
      return Locale.Language(identifier: locale.script?.identifier == "Hant" ? "zh-Hant" : "zh-Hans")
    }
    return locale
  }

  // Only retain the language code in memory, never the article text.
  private static var recentReadingSource: String?

  @available(iOS 26.0, *)
  private static func prepareReading(_ lines: [String], target tag: String, cancel: String) async -> String {
    let availability = LanguageAvailability()
    let supported = await availability.supportedLanguages
    let target = readingLanguage(tag, supported: supported)
    let languages = Set(lines.compactMap { NLLanguageRecognizer.dominantLanguage(for: $0)?.rawValue })
    var same = !languages.isEmpty
    for identifier in languages.sorted() {
      let source = readingLanguage(identifier, supported: supported)
      if source.languageCode == target.languageCode && source.script == target.script { continue }
      same = false
      guard await availability.status(from: source, to: target) == .supported else { continue }
      return await downloadReading(source, target, cancel)
    }
    return same ? "same" : "unavailable"
  }

  @available(iOS 26.0, *)
  private static func downloadReading(_ source: Locale.Language, _ target: Locale.Language,
                                      _ cancel: String) async -> String {
    guard let presenter = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
      .first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController,
      presenter.presentedViewController == nil, presenter.view.window != nil
    else { return "unavailable" }
    return await withCheckedContinuation { continuation in
      var completed = false
      let setup = ReadingLanguageSetup(source: source, target: target, cancel: cancel) { [weak presenter] status in
        guard !completed else { return }
        completed = true
        guard let host = presenter?.presentedViewController as? UIHostingController<ReadingLanguageSetup>
        else { continuation.resume(returning: "cancelled"); return }
        host.dismiss(animated: false) { continuation.resume(returning: status) }
      }
      let host = UIHostingController(rootView: setup)
      host.modalPresentationStyle = .overFullScreen
      host.view.backgroundColor = .clear
      presenter.present(host, animated: false)
    }
  }

  @available(iOS 26.0, *)
  static func readingLanguages(target tag: String, locale: String) async -> [[String: Any]] {
    let availability = LanguageAvailability()
    let display = Locale(identifier: locale)
    let supported = await availability.supportedLanguages
    let target = readingLanguage(tag, supported: supported)
    var rows = [[String: Any]]()
    for language in supported {
      let id = language.languageCode?.identifier == "zh"
        ? (language.script?.identifier == "Hant" ? "zh-Hant" : "zh-Hans")
        : language.minimalIdentifier
      let name = display.localizedString(forIdentifier: id) ?? id
      rows.append(["tag": id, "name": name,
                   "selected": language.minimalIdentifier == target.minimalIdentifier])
    }
    return rows.sorted { ($0["name"] as? String ?? "").compare($1["name"] as? String ?? "", locale: display) == .orderedAscending }
  }

  // Automatic translation never prompts or downloads language packs.
  @available(iOS 26.0, *)
  private static func reportTranslations(_ lines: [String], target tag: String) async -> [String: String] {
    let availability = LanguageAvailability()
    let supported = await availability.supportedLanguages
    let target = readingLanguage(tag, supported: supported)
    var batches = [String: [TranslationSession.Request]]()
    for text in Set(lines) where !text.isEmpty {
      guard let language = NLLanguageRecognizer.dominantLanguage(for: text) else { continue }
      let source = readingLanguage(language.rawValue, supported: supported)
      if source.languageCode == target.languageCode && source.script == target.script { continue }
      batches[language.rawValue, default: []].append(.init(sourceText: text))
    }
    if let mostFrequent = batches.max(by: { $0.value.count < $1.value.count }) {
      recentReadingSource = mostFrequent.key
    }
    var translated = [String: String]()
    for (identifier, requests) in batches {
      let source = readingLanguage(identifier, supported: supported)
      guard await availability.status(from: source, to: target) == .installed else { continue }
      let session = TranslationSession(installedSource: source, target: target)
      do {
        for response in try await session.translations(from: requests) {
          if !response.targetText.isEmpty && response.targetText != response.sourceText {
            translated[response.sourceText] = response.targetText
          }
        }
      } catch {
        // A malformed headline should not drop every other item in the batch.
        for request in requests where !Task.isCancelled {
          if let response = try? await session.translate(request.sourceText),
             !response.targetText.isEmpty, response.targetText != request.sourceText {
            translated[request.sourceText] = response.targetText
          }
        }
      }
    }
    return translated
  }
  #endif

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) async throws {
    let args = call.arguments as? [String: Any] ?? [:]
    let center = UNUserNotificationCenter.current()
    switch call.method {
    case "reportProgressMode":
      guard #available(iOS 26.0, *) else { return result(nil) }
      if let system = args["system"] as? Bool {
        UserDefaults.standard.usesSystemReportProgress = system
      }
      result(UserDefaults.standard.usesSystemReportProgress)
    case "beginManualReport":
      guard let id = args["id"] as? String, let title = args["title"] as? String,
            let subtitle = args["subtitle"] as? String else { return result(nil) }
      // A continued task always provides system UI. Never start a second
      // activity when the scheduler accepts the same report.
      if #available(iOS 26.0, *), UserDefaults.standard.usesSystemReportProgress,
         ContinuedReports.shared.begin(id, title: args["shortTitle"] as? String ?? title, subtitle: subtitle,
                                       locale: (args["locale"] as? String).map { Locale(identifier: $0) } ?? .current) {
        // Distinguish an accepted submission from a short lease or ActivityKit fallback.
        return result("continued:" + id)
      }
      if #available(iOS 16.2, *), let cancel = args["cancel"] as? String,
         let locale = args["locale"] as? String {
        let attributes = ReportActivity(startedAt: Date(), requestID: id,
                                        title: args["shortTitle"] as? String ?? title,
                                        cancel: cancel, locale: locale)
        if ReportActivities.shared.start(attributes, subtitle) {
          _ = beginManualReport(id)
          return result(id)
        }
      }
      result(beginManualReport())
    case "manualReportProgress":
      if let id = args["id"] as? String, let units = args["units"] as? Int,
         let subtitle = args["subtitle"] as? String {
        if #available(iOS 26.0, *) {
          ContinuedReports.shared.update(id, Int64(units), subtitle: subtitle)
        }
        if #available(iOS 16.2, *) {
          ReportActivities.shared.update(id, units: units, stage: subtitle)
        }
      }
      result(nil)
    case "endManualReport":
      if let id = args["id"] as? String {
        if #available(iOS 26.0, *) {
          ContinuedReports.shared.finish(id, success: args["success"] as? Bool == true,
                                         subtitle: args["subtitle"] as? String)
        }
        if #available(iOS 16.2, *) {
          if let message = args["message"] as? String,
             ReportActivities.shared.showResult(id, success: args["success"] as? Bool == true,
               message: message, release: { [weak self] in self?.endManualReport(id) }) {
            return result(nil)
          }
          await ReportActivities.shared.finish(id)
        }
        endManualReport(id)
      }
      result(nil)
    case "canTranslateHeadlines":
      #if canImport(Translation)
      if #available(iOS 26.0, *) { return result(true) }
      #endif
      result(false)
    case "readingLanguages":
      #if canImport(Translation)
      if #available(iOS 26.0, *), let target = args["target"] as? String,
         let locale = args["locale"] as? String {
        return result(await Self.readingLanguages(target: target, locale: locale))
      }
      #endif
      result([])
    case "prepareReadingTarget":
      #if canImport(Translation)
      if #available(iOS 26.0, *), let target = args["target"] as? String,
         let locale = args["locale"] as? String, let cancel = args["cancel"] as? String {
        let availability = LanguageAvailability()
        let supported = await availability.supportedLanguages
        let to = Self.readingLanguage(target, supported: supported)
        // iOS prepares a language pair. Avoid guessing another source when
        // the current app language is also the requested target.
        for tag in [Self.recentReadingSource, locale].compactMap({ $0 }) {
          let from = Self.readingLanguage(tag, supported: supported)
          if from.languageCode == to.languageCode && from.script == to.script { continue }
          guard supported.contains(where: { $0.minimalIdentifier == from.minimalIdentifier }) else { continue }
          switch await availability.status(from: from, to: to) {
          case .installed: return result("ready")
          case .supported: return result(await Self.downloadReading(from, to, cancel))
          default: return result("unsupported")
          }
        }
        return result("deferred")
      }
      #endif
      result("unavailable")
    case "prepareReadingTranslation":
      #if canImport(Translation)
      if #available(iOS 26.0, *), let target = args["target"] as? String,
         let cancel = args["cancel"] as? String,
         let lines = args["lines"] as? [String], lines.count <= 12 {
        return result(await Self.prepareReading(lines, target: target, cancel: cancel))
      }
      #endif
      result("unavailable")
    case "reportTranslations":
      #if canImport(Translation)
      if #available(iOS 26.0, *),
         let target = args["target"] as? String,
         let lines = args["lines"] as? [String], lines.count <= 12 {
        return result(await Self.reportTranslations(lines, target: target))
      }
      #endif
      result([String: String]())
    case "hasKey", "saveKey", "readKey", "deleteKey":
      guard let account = args["account"] as? String, account.count == 64 else {
        throw CocoaError(.coderInvalidValue)
      }
      let operation = call.method
      let value = args["value"] as? String
      let stored = try await Task.detached {
        try ExploreCredential.perform(operation, account: account, value: value)
      }.value
      if operation == "hasKey" { result(stored != nil) } else { result(stored) }
    case "ready":
      ready = true
      startIfReady()
      result(nil)
    case "protect":
      var dir = try FileManager.default.url(for: .applicationSupportDirectory,
        in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("explore")
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
        attributes: [.protectionKey: FileProtectionType.complete])
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try dir.setResourceValues(values)
      result(nil)
    case "newsBadge":
      guard let count = args["count"] as? Int, count >= 0 else {
        throw CocoaError(.coderInvalidValue)
      }
      try await center.setBadgeCount(count)
      result(nil)
    case "schedule":
      let hours = args["hours"] as? Int ?? 0
      let defaults = UserDefaults.standard
      let changed = defaults.integer(forKey: hoursKey) != hours
      defaults.set(hours, forKey: hoursKey)
      let prefix = Self.prefix + "daily."
      let minutes = Set((args["daily"] as? [Int] ?? []).filter { (0..<1440).contains($0) })
      let ids = Set(minutes.map { prefix + String($0) })
      let stale = await center.pendingNotificationRequests().map(\.identifier).filter {
        $0.hasPrefix(prefix) && !ids.contains($0)
      }
      center.removePendingNotificationRequests(withIdentifiers: stale)
      for minute in minutes {
        let content = UNMutableNotificationContent()
        content.title = "iAssets"
        content.body = args["body"] as? String ?? ""
        content.sound = .default
        let date = DateComponents(hour: minute / 60, minute: minute % 60)
        let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
        try await center.add(UNNotificationRequest(identifier: prefix + String(minute),
                                                   content: content, trigger: trigger))
      }
      let queued = await BGTaskScheduler.shared.pendingTaskRequests()
      if changed || (hours > 0 && !queued.contains(where: { $0.identifier == identifier })) {
        do { try scheduleNext() }
        catch {
          // Scheduling is best-effort. Foreground collection and calendar
          // reminders must remain available even when iOS denies background work.
          result((error as NSError).code)
          return
        }
      }
      result(0)
    case "alert":
      let status = await center.notificationSettings().authorizationStatus
      guard status == .authorized || status == .provisional || status == .ephemeral else {
        result(FlutterError(code: "notifications_disabled", message: nil, details: nil))
        return
      }
      guard let id = args["id"] as? String else { throw CocoaError(.coderInvalidValue) }
      let content = UNMutableNotificationContent()
      content.title = "iAssets"
      if let key = args["targetKey"] as? String {
        content.userInfo = ["targetKey": key]
      }
      content.body = args["body"] as? String ?? ""
      content.sound = .default
      try await center.add(UNNotificationRequest(identifier: Self.prefix + "event." + id,
                                                 content: content, trigger: nil))
      result(nil)
    case "modelAvailable", "summarize":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability {
        if call.method == "modelAvailable" { return result(true) }
        guard let input = call.arguments as? [String: String],
              let prompt = input["prompt"], let instructions = input["instructions"]
        else { throw CocoaError(.coderInvalidValue) }
        let response = try await LanguageModelSession(instructions: instructions).respond(to: prompt)
        return result(response.content)
      }
      #endif
      result(call.method == "modelAvailable" ? false : nil)
    default: result(FlutterMethodNotImplemented)
    }
  }
}


/// Existing device-only keys stay local until the user tests and saves again.
private enum ExploreCredential {
  static func perform(_ operation: String, account: String, value: String?) throws -> String? {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "org.bitlap.assets.explore.models",
      kSecAttrAccount as String: account,
      kSecAttrSynchronizable as String: false
    ]
    let local = query
    query[kSecAttrSynchronizable as String] = true
    var status: OSStatus
    switch operation {
    case "saveKey":
      guard let value, !value.isEmpty else { throw CocoaError(.coderInvalidValue) }
      let attributes: [String: Any] = [
        kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
        kSecValueData as String: Data(value.utf8)
      ]
      status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
      if status == errSecItemNotFound {
        status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
      }
      if status == errSecSuccess {
        let cleanup = SecItemDelete(local as CFDictionary)
        guard cleanup == errSecSuccess || cleanup == errSecItemNotFound else { throw CocoaError(.fileWriteUnknown) }
      }
    case "deleteKey":
      let cleanup = SecItemDelete(local as CFDictionary)
      guard cleanup == errSecSuccess || cleanup == errSecItemNotFound else { throw CocoaError(.fileWriteUnknown) }
      status = SecItemDelete(query as CFDictionary)
      if status == errSecItemNotFound { return nil }
    case "readKey", "hasKey":
      var request = query
      request[kSecMatchLimit as String] = kSecMatchLimitOne
      if operation == "readKey" { request[kSecReturnData as String] = true }
      var item: CFTypeRef?
      // An existing local credential takes precedence until explicitly replaced.
      request[kSecAttrSynchronizable as String] = false
      status = SecItemCopyMatching(request as CFDictionary, &item)
      if status == errSecItemNotFound {
        request[kSecAttrSynchronizable as String] = true
        status = SecItemCopyMatching(request as CFDictionary, &item)
      }
      if status == errSecItemNotFound { return nil }
      if status == errSecSuccess {
        if operation == "hasKey" { return "" }
        guard let data = item as? Data, let key = String(data: data, encoding: .utf8)
          else { throw CocoaError(.coderInvalidValue) }
        return key
      }
    default: throw CocoaError(.coderInvalidValue)
    }
    guard status == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
    return nil
  }
}

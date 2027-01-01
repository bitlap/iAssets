import ActivityKit
import AppIntents
import Foundation

@available(iOS 16.2, *)
struct ReportActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var units: Int
    var stage: String
    // nil for a running activity, including states encoded by previous builds.
    var succeeded: Bool?
    var fraction: Double { Double(units) / 1000 }
  }

  var destination: URL? { URL(string: "iassets://report/\(requestID)") }

  let startedAt: Date
  let requestID: String
  let title: String
  let cancel: String
  let locale: String
}

@available(iOS 17.0, *)
struct CancelReportIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Cancel"
  static var isDiscoverable: Bool { false }
  @MainActor static var stop: ((String) -> Void)?
  @Parameter(title: "ID") var requestID: String

  init() {}
  init(_ id: String) { requestID = id }

  @MainActor
  func perform() async throws -> some IntentResult {
    Self.stop?(requestID)
    return .result()
  }
}

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private let reportBlue = Color(red: 0.39, green: 0.70, blue: 1)

private struct ReportIcon: View {
  private static let logo = Bundle.main.url(forResource: "icon_60@3x", withExtension: "png")
    .flatMap { UIImage(contentsOfFile: $0.path) }
  let size: CGFloat
  var body: some View {
    Group {
      if let logo = Self.logo {
        Image(uiImage: logo).resizable().scaledToFit()
      } else {
        Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(reportBlue)
      }
    }
      .frame(width: size, height: size)
      .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
      .accessibilityHidden(true)
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct ReportRing: View {
  let context: ActivityViewContext<ReportActivity>
  var body: some View {
    ZStack {
      Circle().stroke(reportBlue.opacity(0.24), lineWidth: 3)
      Circle().trim(from: 0, to: context.state.fraction)
        .stroke(reportBlue, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }.frame(width: 20, height: 20).padding(2)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: context.state.stage))
      .accessibilityValue(Text(context.state.fraction, format: .percent.precision(.fractionLength(0))))
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct ReportTitle: View {
  let context: ActivityViewContext<ReportActivity>
  let size: CGFloat
  var body: some View {
    HStack(spacing: 6) {
      ReportIcon(size: size)
      Text(verbatim: context.attributes.title)
        .font(.headline).lineLimit(1).minimumScaleFactor(0.65)
    }
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct ReportElapsed: View {
  let attributes: ReportActivity
  var compact = false

  var body: some View {
    // SwiftUI advances the timer without waking the app or publishing new activity states.
    Text(attributes.startedAt, style: .timer)
      .font(.subheadline.monospacedDigit())
      .foregroundStyle(.white.opacity(0.85))
      .environment(\.locale, Locale(identifier: attributes.locale))
      .lineLimit(1).minimumScaleFactor(0.7)
      .multilineTextAlignment(.trailing)
      .frame(width: compact ? 48 : 60, alignment: .trailing)
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct ReportPercent: View {
  let context: ActivityViewContext<ReportActivity>
  var body: some View {
    Text(context.state.fraction, format: .percent.precision(.fractionLength(0)))
      .font(.headline.monospacedDigit()).foregroundStyle(reportBlue)
      .environment(\.locale, Locale(identifier: context.attributes.locale))
      .layoutPriority(1)
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct ReportOutcome: View {
  let state: ReportActivity.ContentState
  var body: some View {
    let success = state.succeeded == true
    Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
      .font(.system(size: 20, weight: .semibold))
      .foregroundStyle(success ? Color.green : Color.orange)
      .accessibilityLabel(Text(verbatim: state.stage))
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct ReportPanel: View {
  let context: ActivityViewContext<ReportActivity>
  let expanded: Bool
  var body: some View {
    if context.state.succeeded != nil {
      HStack(spacing: 12) {
        if !expanded { ReportIcon(size: 34) }
        VStack(alignment: .leading, spacing: 3) {
          if !expanded {
            Text(verbatim: context.attributes.title).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
          }
          Text(verbatim: context.state.stage).font(.subheadline)
            .foregroundStyle(.white.opacity(0.85)).lineLimit(3).minimumScaleFactor(0.8)
        }
        Spacer(minLength: 0)
        if !expanded { ReportOutcome(state: context.state).accessibilityHidden(true) }
      }
      .foregroundStyle(.white)
      .padding(.horizontal, expanded ? 6 : 18)
      .padding(.vertical, expanded ? 4 : 16)
    } else {
      running
    }
  }

  private var running: some View {
    VStack(spacing: 10) {
      if !expanded {
        HStack(spacing: 10) {
          ReportTitle(context: context, size: 34)
          Spacer(minLength: 2)
          ReportElapsed(attributes: context.attributes)
          ReportPercent(context: context)
        }
      }
      ProgressView(value: context.state.fraction).tint(reportBlue)
      HStack(spacing: 10) {
        Text(verbatim: context.state.stage)
          .font(.subheadline).foregroundStyle(.white.opacity(0.82))
          .lineLimit(2).minimumScaleFactor(0.8)
        Spacer(minLength: 0)
        if #available(iOSApplicationExtension 17.0, *) {
          Button(intent: CancelReportIntent(context.attributes.requestID)) {
            Text(verbatim: context.attributes.cancel).font(.subheadline.weight(.medium))
              .lineLimit(1).minimumScaleFactor(0.8)
              .padding(.horizontal, 15).frame(minHeight: 32)
              .background(.white.opacity(0.16), in: Capsule())
              .frame(minHeight: 40)
          }.buttonStyle(.plain).layoutPriority(1)
        }
      }
    }
    .foregroundStyle(.white)
    .environment(\.locale, Locale(identifier: context.attributes.locale))
    .padding(.horizontal, expanded ? 6 : 18)
    .padding(.top, expanded ? 6 : 16)
    .padding(.bottom, expanded ? 0 : 10)
  }
}

@available(iOSApplicationExtension 16.2, *)
struct ReportActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: ReportActivity.self) { context in
      ReportPanel(context: context, expanded: false)
        .widgetURL(context.attributes.destination)
        .activityBackgroundTint(Color(red: 0.06, green: 0.09, blue: 0.14).opacity(0.92))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading, priority: 1) {
          ViewThatFits(in: .horizontal) {
            ReportTitle(context: context, size: 24).fixedSize()
            Text(verbatim: context.attributes.title)
              .font(.subheadline.weight(.semibold))
              .lineLimit(1).fixedSize()
            Text(verbatim: context.attributes.title)
              .font(.caption.weight(.semibold))
              .lineLimit(2).minimumScaleFactor(0.8)
          }
          .frame(minHeight: 28).padding(.leading, 6)
        }
        DynamicIslandExpandedRegion(.trailing) {
          HStack(spacing: 8) {
            if context.state.succeeded != nil {
              ReportOutcome(state: context.state).accessibilityHidden(true)
            } else {
              ReportElapsed(attributes: context.attributes)
              ReportPercent(context: context)
            }
          }.frame(height: 28).padding(.trailing, 6)
        }
        DynamicIslandExpandedRegion(.bottom) {
          ReportPanel(context: context, expanded: true)
        }
      } compactLeading: {
        ReportIcon(size: 23)
      } compactTrailing: {
        if context.state.succeeded != nil {
          ReportOutcome(state: context.state)
        } else {
          ReportElapsed(attributes: context.attributes, compact: true)
        }
      } minimal: {
        if context.state.succeeded != nil {
          ReportOutcome(state: context.state)
        } else {
          ReportRing(context: context)
        }
      }.widgetURL(context.attributes.destination).keylineTint(reportBlue)
    }
  }
}

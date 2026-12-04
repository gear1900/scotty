import ActivityKit
import AlarmKit
import SwiftUI
import WidgetKit

private let gruen = Color(red: 0.259, green: 0.745, blue: 0.451)

/// Karte zum Wecker auf dem Sperrbildschirm und in der Dynamic Island. Das Klingeln selbst zeigt iOS; diese Karte
/// braucht AlarmKit für die Zeit dazwischen, also fürs Schlummern („klingelt wieder in 8:59“).
struct WeckerKarte: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<WeckerMeta>.self) { kontext in
            HStack(spacing: 12) {
                Image(systemName: "alarm.fill")
                    .font(.title2)
                    .foregroundStyle(gruen)
                VStack(alignment: .leading, spacing: 2) {
                    Text(WeckerText.titel(kontext.state))
                        .font(.headline)
                    Text(WeckerText.unterzeile(kontext.state))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                WeckerUhr(zustand: kontext.state)
                    .font(.system(.title, design: .rounded).weight(.bold))
            }
            .padding(14)
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { kontext in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(WeckerText.titel(kontext.state), systemImage: "alarm.fill")
                        .font(.headline)
                        .foregroundStyle(gruen)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WeckerUhr(zustand: kontext.state)
                        .font(.headline)
                        .padding(.trailing, 4)
                }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundStyle(gruen)
            } compactTrailing: {
                WeckerUhr(zustand: kontext.state).frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "alarm.fill").foregroundStyle(gruen)
            }
        }
    }
}

private enum WeckerText {
    static func titel(_ z: AlarmPresentationState) -> String {
        switch z.mode {
        case .countdown, .paused: "Schlummern"
        default: "Wecker"
        }
    }

    static func unterzeile(_ z: AlarmPresentationState) -> String {
        switch z.mode {
        case .countdown: "klingelt gleich wieder"
        case .paused: "angehalten"
        default: "klingelt"
        }
    }
}

/// Restzeit bis zum nächsten Klingeln bzw. die Weckzeit.
private struct WeckerUhr: View {
    let zustand: AlarmPresentationState

    var body: some View {
        switch zustand.mode {
        case .countdown(let c):
            Text(timerInterval: min(Date.now, c.fireDate)...c.fireDate, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        case .alert(let a):
            Text(String(format: "%02d:%02d", a.time.hour, a.time.minute))
                .monospacedDigit()
        default:
            Image(systemName: "pause.fill")
        }
    }
}

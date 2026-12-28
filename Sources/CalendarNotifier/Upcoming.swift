import AppKit
import NotifierCore
import SwiftUI

/// Moves on at the start of every minute, like the clock in the menu bar.
@MainActor
@Observable
final class Clock {
    private(set) var now = Date.now

    func refresh() { now = .now }

    func run() async {
        while !Task.isCancelled {
            refresh()
            let left = 60 - now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds(left), tolerance: .milliseconds(100))
        }
    }
}

extension NotionCalendarLink {
    static var isAppHidden: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.cron.electron")
            .contains { $0.activationPolicy == .accessory }
    }
}

extension UpcomingEvent {
    @MainActor
    func open(in app: CalendarApp) {
        let url = switch app {
        case .google: event.googleCalendarURL(account: account, calendarID: calendarID)
        case .notion: NotionCalendarLink(event: event).map { NotionCalendarLink.isAppHidden ? $0.urlWhenHidden : $0.url }
        }
        if let url { NSWorkspace.shared.open(url) }
    }
}

struct EventCard: View {
    let event: UpcomingEvent
    let now: Date
    let calendarApp: CalendarApp
    let open: () -> Void
    let join: (URL) -> Void
    @Environment(\.interfaceStyle) private var style

    var body: some View {
        let tint = event.isHappening(at: now) ? color.opacity(0.15) : nil
        if style == .grouped {
            card(shape: AnyShape(.rect)).background(tint ?? .clear)
        } else {
            let shape = RoundedRectangle(cornerRadius: style == .plain ? 10 : 16)
            card(shape: AnyShape(shape)).surface(shape, tint: tint, isInteractive: true, isCard: true)
        }
    }

    private func card(shape: AnyShape) -> some View {
        let joinURL = event.event.joinURL
        return Button(action: open) {
            HStack(spacing: 10) {
                Capsule().fill(color).frame(width: 4, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title).fontWeight(.medium)
                    Text(event.detail(at: now)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if joinURL != nil { joinLabel.hidden() }
            }
            .padding(Self.padding)
        }
        .buttonStyle(HoverButtonStyle(shape: shape))
        .help("Open in \(calendarApp.label)")
        .accessibilityHint("Opens in \(calendarApp.label)")
        .overlay(alignment: .trailing) {
            if let joinURL {
                // The card's highlight shows through the gray button, so the button's own has to be stronger to be seen.
                Button { join(joinURL) } label: { joinLabel }
                    .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule), hoverOpacity: event.isJoinable(at: now) ? 0.09 : 0.18))
                    .help("Join Video Call")
                    .accessibilityLabel("Join \(event.title)")
                    .padding(.trailing, Self.padding)
            }
        }
    }

    static let padding: CGFloat = 10

    private var color: Color { Color(calendarOf: event) }

    /// Stands out only when it is time to join.
    @ViewBuilder
    private var joinLabel: some View {
        if event.isJoinable(at: now) {
            Text("Join")
                .fontWeight(.medium)
                .foregroundStyle(event.color.map(Color.isPale(hex:)) == true ? .black : .white)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(color, in: .capsule)
        } else {
            Image(systemName: "video.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 26)
                .background(.quaternary, in: .capsule)
        }
    }
}

struct AllDayChip: View {
    let event: UpcomingEvent
    let calendarApp: CalendarApp
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 5) {
                Circle().fill(Color(calendarOf: event)).frame(width: 6, height: 6)
                Text(event.title).font(.caption).lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 22)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
        .help("Open in \(calendarApp.label)")
        .accessibilityLabel("\(event.title), all day")
        .accessibilityHint("Opens in \(calendarApp.label)")
        .surface(.capsule, isInteractive: true)
    }
}

/// Fills each row before starting the next one.
struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(of: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(of: subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(of subviews: Subviews, width: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero
        return subviews.map { subview in
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            // Rounding can make the last chip of a row look too wide by a hair.
            if origin.x > 0, origin.x + size.width > width + 0.5 { origin = CGPoint(x: 0, y: origin.y + size.height + spacing) }
            defer { origin.x += size.width + spacing }
            return CGRect(origin: origin, size: size)
        }
    }
}

private extension Color {
    init(calendarOf event: UpcomingEvent) { self = event.color.flatMap(Color.init(hex:)) ?? .accentColor }

    /// White text would be hard to read on it.
    static func isPale(hex: String) -> Bool {
        guard let color = Color(hex: hex)?.resolve(in: EnvironmentValues()) else { return false }
        return 0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue > 0.37
    }
}

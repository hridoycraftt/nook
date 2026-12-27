import SwiftUI
import AppKit

/// Whether the view is really on screen. The open island's content stays loaded while the
/// island is closed (so it opens instantly and never slides in), but then nobody sees it:
/// clocks, progress bars, the camera and polling stores pause until it is shown again.
private struct NookLiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var nookLive: Bool {
        get { self[NookLiveKey.self] }
        set { self[NookLiveKey.self] = newValue }
    }
}

/// Turns something on while the view is on screen and visible, off otherwise, keeping a
/// store's on/off count balanced however often the view appears or hides.
struct WhileLive: ViewModifier {
    let set: (Bool) -> Void
    @Environment(\.nookLive) private var live
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .onAppear { update(live) }
            .onDisappear { update(false) }
            .onChange(of: live) { _, value in update(value) }
    }

    private func update(_ want: Bool) {
        guard want != on else { return }
        on = want
        set(want)
    }
}

extension View {
    func whileLive(_ set: @escaping (Bool) -> Void) -> some View { modifier(WhileLive(set: set)) }
}

/// What a LiveTimeline hands its content: the time to show.
struct LiveTick { let date: Date }

/// A clock that ticks only while its view is visible (see `nookLive`); hidden, it shows the
/// time once and stops waking the app up.
struct LiveTimeline<Content: View>: View {
    let every: TimeInterval
    @ViewBuilder let content: (LiveTick) -> Content
    @Environment(\.nookLive) private var live

    var body: some View {
        if live {
            TimelineView(.periodic(from: .now, by: every)) { context in content(LiveTick(date: context.date)) }
        } else {
            content(LiveTick(date: Date()))
        }
    }
}

/// Whether the displays are asleep or the user is switched out. Nook's polling timers skip
/// their work meanwhile: nobody can see the result, and the Mac can rest.
enum ScreenState {
    private(set) static var resting = false
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        let center = NSWorkspace.shared.notificationCenter
        for (name, value) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                              (NSWorkspace.sessionDidResignActiveNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in resting = value }
        }
    }
}


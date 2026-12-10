import AppKit
import EventKit
import ServiceManagement

final class TimerApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = EKEventStore()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var upcoming: [EKEvent] = []
    var next: EKEvent? { upcoming.first }
    var refreshAfter = Date.distantPast
    var clock: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        item.menu = menu
        item.button?.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Next meeting")
        item.button?.imagePosition = .imageLeading
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .EKEventStoreChanged, object: store)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
        refresh()
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined { requestAccess() }
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    @objc func requestAccess() {
        store.requestFullAccessToEvents { _, _ in DispatchQueue.main.async { self.refresh() } }
    }

    @objc func refresh() {
        let now = Date()
        upcoming = []
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            var start = now
            for days in [1, 7, 31, 327] {
                let end = Calendar.current.date(byAdding: .day, value: days, to: start)!
                let query = store.predicateForEvents(withStart: start, end: end, calendars: nil)
                let matches = store.events(matching: query).filter { event in
                    event.startDate > now && event.startDate >= start && event.startDate < end && !event.isAllDay && event.status != .canceled &&
                    !(event.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined }
                }.sorted {
                    if $0.startDate != $1.startDate { return $0.startDate < $1.startDate }
                    return ($0.calendar.calendarIdentifier, $0.calendarItemIdentifier) <
                           ($1.calendar.calendarIdentifier, $1.calendarItemIdentifier)
                }
                upcoming.append(contentsOf: matches.prefix(3 - upcoming.count))
                if upcoming.count == 3 { break }
                start = end
            }
        }
        refreshAfter = now.addingTimeInterval(next == nil ? 300 : 60)
        draw()
    }

    func tick() {
        if Date() >= refreshAfter || next.map({ $0.startDate <= Date() }) == true { refresh() }
        else { draw() }
    }

    func draw() {
        let allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let label = next.map { event in
            let minutes = max(1, Int(ceil(event.startDate.timeIntervalSinceNow / 60)))
            let title = eventTitle(event)
            let compact = title.count > 32 ? String(title.prefix(31)) + "…" : title
            return " \(minutes)m · \(compact)"
        } ?? (allowed ? " —" : " !")
        if item.button?.title != label { item.button?.title = label }
        item.button?.toolTip = next?.title ?? (allowed ? "No upcoming event in the next year" : "Calendar access needed")
    }

    func eventTitle(_ event: EKEvent) -> String {
        let title = (event.title ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return title.isEmpty ? "Untitled event" : title
    }

    func add(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
        let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        row.target = self
        return row
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if EKEventStore.authorizationStatus(for: .event) != .fullAccess {
            _ = add("Calendar access needed")
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                _ = add("Allow Calendar Access…", #selector(requestAccess))
            } else { _ = add("Open Calendar Privacy Settings…", #selector(privacy)) }
        } else if !upcoming.isEmpty {
            for event in upcoming {
                if event !== upcoming.first { menu.addItem(.separator()) }
                _ = add(eventTitle(event))
                let when = event.startDate.formatted(date: .abbreviated, time: .shortened)
                let details = [when, event.calendar.title, event.calendar.source.title]
                _ = add(details.joined(separator: " · "))
            }
        } else { _ = add("No upcoming timed events in the next year") }
        menu.addItem(.separator())
        let login = add("Launch at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        _ = add("Quit Meeting Timer", #selector(quit))
    }

    @objc func toggleLogin() {
        do {
            switch SMAppService.mainApp.status {
            case .enabled: try SMAppService.mainApp.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch { NSAlert(error: error).runModal() }
    }
    @objc func privacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = TimerApp()
app.delegate = delegate
app.run()

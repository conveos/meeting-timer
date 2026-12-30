import AppKit
import EventKit
import ServiceManagement

final class TimerApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = EKEventStore()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var upcoming: ArraySlice<EKEvent> = []
    var next: EKEvent? { upcoming.first }
    var refreshAfter = Date.distantPast
    var alarmDates: ArraySlice<Date> = []
    var lastAlarmCheck = Date()
    let knock = Bundle.main.url(forResource: "Knock", withExtension: "wav")
        .flatMap { NSSound(contentsOf: $0, byReference: false) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        item.menu = menu
        item.button?.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Next meeting")
        item.button?.imagePosition = .imageLeading
        NotificationCenter.default.addObserver(self, selector: #selector(calendarDidChange), name: .EKEventStoreChanged, object: store)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(calendarDidChange), name: NSWorkspace.didWakeNotification, object: nil)
        refresh()
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined { requestAccess() }
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(clock, forMode: .common)
    }

    @objc func requestAccess() {
        store.requestFullAccessToEvents { _, _ in DispatchQueue.main.async { self.refresh() } }
    }

    @objc func calendarDidChange() {
        DispatchQueue.main.async { self.refresh() }
    }

    func refresh() {
        let now = Date()
        upcoming = []
        alarmDates = []
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            // Include recently started events so alerts at the start survive a refresh.
            let start = now.addingTimeInterval(-60)
            let end = Calendar.current.date(byAdding: .day, value: 366, to: now)!
            let query = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            let events = store.events(matching: query).filter { event in
                !event.isAllDay && event.status != .canceled &&
                !(event.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined }
            }
            upcoming = events.filter { $0.startDate > now && $0.startDate < end }.sorted {
                if $0.startDate != $1.startDate { return $0.startDate < $1.startDate }
                return ($0.calendar.calendarIdentifier, $0.calendarItemIdentifier) <
                       ($1.calendar.calendarIdentifier, $1.calendarItemIdentifier)
            }[...]
            alarmDates = events.flatMap { event in
                (event.alarms ?? []).compactMap { alarm in
                    Self.triggerDate(for: alarm, eventStart: event.startDate)
                }
            }.filter { $0 > lastAlarmCheck }.sorted()[...]
        }
        refreshAfter = now.addingTimeInterval(300)
        update(at: Date())
    }

    func tick() {
        let now = Date()
        if now >= refreshAfter { refresh() }
        else { update(at: now) }
    }

    static func triggerDate(for alarm: EKAlarm, eventStart: Date) -> Date? {
        guard alarm.proximity == .none, alarm.structuredLocation == nil else { return nil }
        return alarm.absoluteDate ?? eventStart.addingTimeInterval(alarm.relativeOffset)
    }

    func update(at now: Date) {
        let due = alarmDates.prefix { $0 <= now }
        if let latest = due.last, now.timeIntervalSince(latest) <= 60 {
            if knock?.play() != true && knock?.isPlaying != true { NSSound.beep() }
        }
        alarmDates = alarmDates.dropFirst(due.count)
        lastAlarmCheck = now
        upcoming = upcoming.drop(while: { $0.startDate <= now })
        draw(at: now)
    }

    static func countdown(_ interval: TimeInterval) -> String {
        let totalMinutes = max(1, Int(ceil(interval / 60)))
        let days = totalMinutes / 1440
        let hours = (totalMinutes / 60) % 24
        let minutes = totalMinutes % 60
        var units: [String] = []
        if days > 0 { units.append("\(days)d") }
        if hours > 0 { units.append("\(hours)h") }
        units.append("\(minutes)m")
        return units.joined(separator: " ")
    }

    func draw(at now: Date) {
        let allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let label = next.map { event in
            let remaining = Self.countdown(event.startDate.timeIntervalSince(now))
            let title = eventTitle(event)
            let compact = title.count > 32 ? String(title.prefix(31)) + "…" : title
            return " \(remaining) · \(compact)"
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
            for event in upcoming.prefix(3) {
                if event !== upcoming.first { menu.addItem(.separator()) }
                let row = add(eventTitle(event), #selector(openEvent(_:)))
                row.representedObject = event
                row.toolTip = "Open in Apple Calendar"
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

    static func calendarURL(itemIdentifier: String, occurrence: Date?) -> URL? {
        var path = "/"
        if let occurrence {
            let date = occurrence.formatted(.iso8601
                .year().month().day().time(includingFractionalSeconds: false)
                .dateSeparator(.omitted).dateTimeSeparator(.standard).timeSeparator(.omitted)
                .timeZone(separator: .omitted))
            path += date + "/"
        }
        let identifierCharacters = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let identifier = itemIdentifier.addingPercentEncoding(withAllowedCharacters: identifierCharacters) else { return nil }
        return URL(string: "ical://ekevent\(path)\(identifier)?method=show&options=more")
    }

    @objc func openEvent(_ sender: NSMenuItem) {
        guard let event = sender.representedObject as? EKEvent,
              let url = Self.calendarURL(itemIdentifier: event.calendarItemIdentifier,
                                         occurrence: event.hasRecurrenceRules ? event.startDate : nil),
              NSWorkspace.shared.open(url) else {
            NSSound.beep()
            return
        }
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

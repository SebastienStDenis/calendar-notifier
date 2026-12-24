import Foundation

public struct Change: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case added
        case updated([Difference])
        case cancelled
    }

    public enum Difference: Equatable, Sendable {
        case date, time, location, title, recurrence, videoLink, details
        case reply(Reply)

        fileprivate var isReply: Bool {
            if case .reply = self { true } else { false }
        }
    }

    public struct Reply: Equatable, Sendable {
        public var name: String
        public var status: String
    }

    public var kind: Kind
    public var event: GoogleEvent

    public init(kind: Kind, event: GoogleEvent) {
        self.kind = kind
        self.event = event
    }

    /// Google also reports a series change on occurrences that were edited separately.
    /// Moving a series replaces those occurrences, so nothing about them is worth reporting then.
    func withoutRepeats(of series: Change, rulesChanged: Bool) -> Change? {
        if series.kind == .added, case .updated(let differences) = kind, differences.allSatisfy(\.isReply) { return self }
        guard case .updated(let seriesDifferences) = series.kind else { return nil }
        if seriesDifferences.contains(.time) || seriesDifferences.contains(.date) || rulesChanged { return nil }
        guard case .updated(let differences) = kind else { return self }
        let kept = differences.filter { !seriesDifferences.contains($0) }
        return kept.isEmpty ? nil : Change(kind: .updated(kept), event: event)
    }

    /// Google doesn't say who made a change. On my own events it was me, unless it is a reply or guests can edit.
    func limited(to enabled: Set<NotificationType>, emails: Set<String>) -> Change? {
        if event.isDeclined(by: emails) { return nil }
        let isMine = event.isOrganized(by: emails)
        switch kind {
        case .added: return !isMine && enabled.contains(.added) ? self : nil
        case .cancelled: return !isMine && enabled.contains(.cancelled) ? self : nil
        case .updated(let differences):
            let showsReplies = isMine && enabled.contains(.replies)
            let showsChanges = (!isMine || event.canBeEditedByGuests(besides: emails)) && enabled.contains(.changed)
            let kept = differences.filter { $0.isReply ? showsReplies : showsChanges }
            return kept.isEmpty ? nil : Change(kind: .updated(kept), event: event)
        }
    }

    /// Each reply gets its own notification.
    func separatingReplies() -> [Change] {
        guard case .updated(let differences) = kind else { return [self] }
        let edits = differences.filter { !$0.isReply }
        let replies = differences.filter(\.isReply)
        return ((edits.isEmpty ? [] : [edits]) + replies.map { [$0] }).map { Change(kind: .updated($0), event: event) }
    }
}

public enum ChangeDetector {
    public static func changes(
        in items: [GoogleEvent], since cache: [String: GoogleEvent], lastSync: Date?, emails: Set<String>,
        enabled: Set<NotificationType>, now: Date
    ) -> [Change] {
        let latest = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let newSplits = latest.values.filter { cache[$0.id] == nil && $0.splitBaseID != nil }
        let shortenedSeries = Set(newSplits.compactMap { previousVersion(of: $0, in: cache, now: now)?.id })
        let undoneSplits = latest.values.filter { isUndoneSplit($0, latest: latest, cache: cache) }.map(\.id)
        let found = latest.values
            .filter { !shortenedSeries.contains($0.id) && !undoneSplits.contains($0.id) }
            .compactMap { change(for: $0, since: cache, lastSync: lastSync, emails: emails, now: now) }
        let byID = Dictionary(found.map { ($0.event.id, $0) }, uniquingKeysWith: { $1 })
        let replacedSeries = Set(newSplits.map(\.id) + undoneSplits)
        return found
            .compactMap { change -> Change? in
                guard let series = change.event.recurringEventId else { return change }
                if replacedSeries.contains(series) { return nil }
                if let original = change.event.originalStartTime?.date {
                    if let end = latest[series]?.seriesEnd, original > end { return nil }
                    if change.kind == .added, let oldEnd = cache[series]?.seriesEnd, original > oldEnd { return nil }
                }
                guard let seriesChange = byID[series] else { return change }
                let rulesChanged = cache[series].map { $0.openEndedRecurrence != latest[series]?.openEndedRecurrence } ?? false
                return change.withoutRepeats(of: seriesChange, rulesChanged: rulesChanged)
            }
            .compactMap { $0.limited(to: enabled, emails: emails) }
            .flatMap { $0.separatingReplies() }
            .sorted { ($0.event.start?.date ?? .distantPast) < ($1.event.start?.date ?? .distantPast) }
    }

    /// Undoing a "this and following" edit deletes the new series and extends the original again.
    private static func isUndoneSplit(
        _ item: GoogleEvent, latest: [String: GoogleEvent], cache: [String: GoogleEvent]
    ) -> Bool {
        item.isCancelled && earlierSeries(than: item, in: cache).contains { saved in
            guard let series = latest[saved.id], !series.isCancelled else { return false }
            return series.seriesEnd > saved.seriesEnd
        }
    }

    private static func earlierSeries(than item: GoogleEvent, in cache: [String: GoogleEvent]) -> [GoogleEvent] {
        guard let baseID = item.splitBaseID else { return [] }
        return cache.values.filter {
            !$0.isCancelled && $0.isSeries && ($0.id == baseID || $0.splitBaseID == baseID) && $0.id < item.id
        }
    }

    private static func change(
        for item: GoogleEvent, since cache: [String: GoogleEvent], lastSync: Date?, emails: Set<String>, now: Date
    ) -> Change? {
        let previous = previousVersion(of: item, in: cache, now: now).flatMap { $0.isCancelled ? nil : $0 }

        if item.isCancelled {
            guard let previous, !previous.hasEnded(by: now), !item.isDeclined(by: emails) else { return nil }
            return Change(kind: .cancelled, event: previous)
        }
        guard let previous else {
            if item.hasEnded(by: now) { return nil }
            // An event can be new here but old in Google, such as one moved from another calendar. Its replies aren't news.
            if item.isOrganized(by: emails), let lastSync, item.wasCreated(after: lastSync) {
                let replies = replies(from: [:], to: item, emails: emails)
                if !replies.isEmpty { return Change(kind: .updated(replies), event: item) }
            }
            return Change(kind: .added, event: item)
        }
        if item.hasEnded(by: now) {
            if previous.hasEnded(by: now) { return nil }
            if item.isSeries { return Change(kind: .cancelled, event: previous) }
        }
        let differences = differences(from: previous, to: item, emails: emails)
        return differences.isEmpty ? nil : Change(kind: .updated(differences), event: item)
    }

    private static func previousVersion(
        of item: GoogleEvent, in cache: [String: GoogleEvent], now: Date
    ) -> GoogleEvent? {
        if let exact = cache[item.id] { return exact }
        if let seriesID = item.recurringEventId, let start = item.originalStartTime {
            return cache[seriesID]?.occurrence(id: item.id, at: start)
        }
        guard !item.isCancelled, !item.hasEnded(by: now) else { return nil }
        return earlierSeries(than: item, in: cache).max { $0.id < $1.id }
    }

    private static func differences(
        from old: GoogleEvent, to new: GoogleEvent, emails: Set<String>
    ) -> [Change.Difference] {
        let isSplit = old.id != new.id
        var result: [Change.Difference] = []
        let timeChanged = isSplit
            ? repeatingTimeChanged(from: old, to: new) || old.duration != new.duration
            : old.start != new.start || old.end != new.end
        if timeChanged { result += dateAndTime(from: old, to: new) }
        if (old.location ?? "") != (new.location ?? "") { result.append(.location) }
        let repeatsChanged = isSplit
            ? old.openEndedRecurrence != new.openEndedRecurrence
            : old.recurrence != new.recurrence
        if old.title != new.title { result.append(.title) }
        if repeatsChanged { result.append(.recurrence) }
        if old.videoLink != new.videoLink { result.append(.videoLink) }
        if (old.description ?? "") != (new.description ?? "") { result.append(.details) }
        return result + replies(from: old.guests(besides: emails), to: new, emails: emails)
    }

    private static func dateAndTime(from old: GoogleEvent, to new: GoogleEvent) -> [Change.Difference] {
        guard let start = old.start, let newStart = new.start, start.isAllDay == newStart.isAllDay else { return [.time] }
        if newStart.isAllDay { return [.date] }
        let clock: Set<Calendar.Component> = [.hour, .minute]
        if old.duration == new.duration, start.components(clock, inZoneOf: newStart) == newStart.components(clock) {
            return [.date]
        }
        let sameDay = Calendar.current.isDate(start.date, inSameDayAs: newStart.date)
        let isSplit = old.id != new.id
        return isSplit || sameDay ? [.time] : [.date, .time]
    }

    private static func repeatingTimeChanged(from old: GoogleEvent, to new: GoogleEvent) -> Bool {
        var parts: Set<Calendar.Component> = [.hour, .minute]
        if old.repeatsOnStartDate("MONTHLY"), new.repeatsOnStartDate("MONTHLY") { parts.insert(.day) }
        if old.repeatsOnStartDate("YEARLY"), new.repeatsOnStartDate("YEARLY") { parts.formUnion([.month, .day]) }
        return old.start?.components(parts) != new.start?.components(parts)
    }

    private static func replies(
        from before: [String: Person]?, to new: GoogleEvent, emails: Set<String>
    ) -> [Change.Difference] {
        guard let before, let after = new.guests(besides: emails) else { return [] }
        return after.compactMap { email, person -> Change.Reply? in
            guard let status = person.responseStatus,
                  status != "needsAction", status != before[email]?.responseStatus else { return nil }
            return Change.Reply(name: person.name, status: status)
        }
        .sorted { $0.name < $1.name }
        .map { .reply($0) }
    }
}

import Foundation

public struct Change: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case added
        case updated([Difference])
        case cancelled
    }

    public enum Difference: Equatable, Sendable {
        case title(old: String)
        case time(oldStart: EventTime?, oldEnd: EventTime?)
        case location(new: String?)
        case videoLink
        case description
        case guests(added: [String], removed: [String])
        case replies([Reply])
        case recurrence

        var type: NotificationType {
            switch self {
            case .title: return .title
            case .time: return .time
            case .location, .videoLink: return .location
            case .description: return .description
            case .guests: return .guests
            case .replies: return .replies
            case .recurrence: return .recurrence
            }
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
        guard case .updated(let seriesDifferences) = series.kind else { return nil }
        let types = Set(seriesDifferences.map(\.type))
        if types.contains(.time) || rulesChanged { return nil }
        guard case .updated(let differences) = kind else { return self }
        let kept = differences.filter { !types.contains($0.type) }
        return kept.isEmpty ? nil : Change(kind: .updated(kept), event: event)
    }

    /// Guest replies are never the organizer's own edit, so they ignore the organizedByMe setting.
    func limited(to enabled: Set<NotificationType>, emails: Set<String>) -> Change? {
        let includesEvent = !event.isOrganized(by: emails) || enabled.contains(.organizedByMe)
        switch kind {
        case .added: return includesEvent && enabled.contains(.added) ? self : nil
        case .cancelled: return includesEvent && enabled.contains(.cancelled) ? self : nil
        case .updated(let differences):
            let kept = differences.filter {
                enabled.contains($0.type) && (includesEvent || $0.type == .replies)
            }
            return kept.isEmpty ? nil : Change(kind: .updated(kept), event: event)
        }
    }
}

public enum ChangeDetector {
    public static func changes(
        in items: [GoogleEvent], since cache: [String: GoogleEvent], emails: Set<String>,
        enabled: Set<NotificationType>, now: Date
    ) -> [Change] {
        let latest = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let newSplits = latest.values.filter { cache[$0.id] == nil && $0.splitBaseID != nil }
        let shortenedSeries = Set(newSplits.compactMap { previousVersion(of: $0, in: cache, now: now)?.id })
        let undoneSplits = latest.values.filter { isUndoneSplit($0, latest: latest, cache: cache) }.map(\.id)
        let found = latest.values
            .filter { !shortenedSeries.contains($0.id) && !undoneSplits.contains($0.id) }
            .compactMap { change(for: $0, since: cache, emails: emails, now: now) }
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
                let rulesChanged = cache[series]?.openEndedRecurrence != latest[series]?.openEndedRecurrence
                return change.withoutRepeats(of: seriesChange, rulesChanged: rulesChanged)
            }
            .compactMap { $0.limited(to: enabled, emails: emails) }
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
        for item: GoogleEvent, since cache: [String: GoogleEvent], emails: Set<String>, now: Date
    ) -> Change? {
        let previous = previousVersion(of: item, in: cache, now: now).flatMap { $0.isCancelled ? nil : $0 }

        if item.isCancelled {
            guard let previous, !previous.hasEnded(by: now) else { return nil }
            return Change(kind: .cancelled, event: previous)
        }
        guard let previous else {
            return item.hasEnded(by: now) ? nil : Change(kind: .added, event: item)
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
        if old.title != new.title { result.append(.title(old: old.title)) }
        let timeChanged = isSplit
            ? repeatingTimeChanged(from: old, to: new) || old.duration != new.duration
            : old.start != new.start || old.end != new.end
        if timeChanged { result.append(.time(oldStart: old.start, oldEnd: old.end)) }
        if (old.location ?? "") != (new.location ?? "") { result.append(.location(new: new.location)) }
        if old.videoLink != new.videoLink { result.append(.videoLink) }
        if (old.description ?? "") != (new.description ?? "") { result.append(.description) }
        let repeatsChanged = isSplit
            ? old.openEndedRecurrence != new.openEndedRecurrence
            : old.recurrence != new.recurrence
        if repeatsChanged { result.append(.recurrence) }
        if let before = old.guests(besides: emails), let after = new.guests(besides: emails) {
            result += guestDifferences(from: before, to: after)
        }
        return result
    }

    private static func repeatingTimeChanged(from old: GoogleEvent, to new: GoogleEvent) -> Bool {
        var parts: Set<Calendar.Component> = [.hour, .minute]
        if old.repeatsOnStartDate("MONTHLY"), new.repeatsOnStartDate("MONTHLY") { parts.insert(.day) }
        if old.repeatsOnStartDate("YEARLY"), new.repeatsOnStartDate("YEARLY") { parts.formUnion([.month, .day]) }
        return old.start?.components(parts) != new.start?.components(parts)
    }

    private static func guestDifferences(
        from old: [String: Person], to new: [String: Person]
    ) -> [Change.Difference] {
        var result: [Change.Difference] = []
        let added = new.filter { old[$0.key] == nil }.map(\.value.name).sorted()
        let removed = old.filter { new[$0.key] == nil }.map(\.value.name).sorted()
        if !added.isEmpty || !removed.isEmpty { result.append(.guests(added: added, removed: removed)) }

        let replies = new.compactMap { email, person -> Change.Reply? in
            guard let before = old[email], let status = person.responseStatus,
                  status != "needsAction", status != before.responseStatus else { return nil }
            return Change.Reply(name: person.name, status: status)
        }
        if !replies.isEmpty { result.append(.replies(replies.sorted { $0.name < $1.name })) }
        return result
    }
}

/// What the app last found out, and what it shows. They only differ while the title sweeps, so that everything that a
/// refresh changes shows at once when the sweep ends.
struct Results<Value> {
    var latest: Value
    private var held: Value?

    init(_ value: Value) { latest = value }

    var shown: Value { held ?? latest }

    mutating func hold() { held = shown }

    /// Also after anything you do yourself, because that has to show right away.
    mutating func release() { held = nil }
}

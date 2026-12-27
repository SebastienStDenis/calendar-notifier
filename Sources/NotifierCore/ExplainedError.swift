/// An error whose text helps you. Texts from macOS, Google and GitHub are not meant for you, so they only go in the log.
public protocol ExplainedError: Error {
    /// Nil when there is nothing particular to do.
    var explanation: String? { get }
}

extension Error {
    public var explanation: String? { (self as? any ExplainedError)?.explanation }
}

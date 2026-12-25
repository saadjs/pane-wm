import AppKit

/// Messages from the `pane` command to the running app. Distributed notifications cost the app
/// nothing while it's idle.
public enum PaneRequest: Equatable, Sendable {
    /// Applies the settings file now and reports anything that isn't working.
    case reload
    case perform(WindowAction)

    private static let command = "command", action = "action", id = "id", problems = "problems"
    private static func requestName(_ app: String) -> Notification.Name { .init("\(app).request") }
    private static func replyName(_ app: String) -> Notification.Name { .init("\(app).reply") }

    /// Answers requests with a list of problems, empty when all is well.
    @MainActor
    public static func listen(as app: String, handler: @escaping @MainActor (PaneRequest) -> [String]) {
        DistributedNotificationCenter.default().addObserver(forName: requestName(app), object: nil, queue: .main) { note in
            let id = note.userInfo?[Self.id] as? String
            let action = (note.userInfo?[Self.action] as? String).flatMap(WindowAction.init)
            let request: PaneRequest? = switch note.userInfo?[command] as? String {
            case "reload": .reload
            case "perform": action.map { .perform($0) }
            default: nil
            }
            guard let id, let request else { return }
            let found = MainActor.assumeIsolated { handler(request) }
            DistributedNotificationCenter.default().postNotificationName(
                replyName(app), object: id, userInfo: [problems: found], deliverImmediately: true
            )
        }
    }

    /// Sends the request and waits for the answer. Nil if the app doesn't reply in time.
    @MainActor
    public func send(to app: String, timeout: TimeInterval = 3) -> [String]? {
        let id = UUID().uuidString
        let center = DistributedNotificationCenter.default()
        let reply = Reply()
        let observer = center.addObserver(forName: Self.replyName(app), object: id, queue: nil) { note in
            reply.problems = note.userInfo?[Self.problems] as? [String] ?? []
        }
        defer { center.removeObserver(observer) }
        var info = [Self.id: id]
        switch self {
        case .reload: info[Self.command] = "reload"
        case .perform(let action):
            info[Self.command] = "perform"
            info[Self.action] = action.rawValue
        }
        center.postNotificationName(Self.requestName(app), object: nil, userInfo: info, deliverImmediately: true)
        let deadline = Date(timeIntervalSinceNow: timeout)
        while reply.problems == nil, Date() < deadline {
            RunLoop.main.run(mode: .default, before: deadline)
        }
        return reply.problems
    }

    /// Only touched on the main run loop.
    private final class Reply: @unchecked Sendable {
        var problems: [String]?
    }
}

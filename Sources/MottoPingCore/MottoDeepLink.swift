import Foundation

public enum MottoDeepLinkDestination: Equatable, Sendable {
    case motto(UUID)
    case library

    public init?(url: URL) {
        guard url.scheme?.lowercased() == "mottoping" else { return nil }
        switch url.host?.lowercased() {
        case "motto":
            guard let rawID = url.pathComponents.dropFirst().first,
                  let id = UUID(uuidString: rawID) else { return nil }
            self = .motto(id)
        case "library":
            self = .library
        default:
            return nil
        }
    }
}

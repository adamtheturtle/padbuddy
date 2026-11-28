import Foundation

/// Publish the first available prefix immediately, then keep progress work off each page arrival.
nonisolated struct SnapshotPublicationGate {
    private var nextPublication: ContinuousClock.Instant?

    mutating func shouldPublish(at now: ContinuousClock.Instant = ContinuousClock.now) -> Bool {
        if let nextPublication, now < nextPublication {
            return false
        }

        nextPublication = now.advanced(by: .milliseconds(200))
        return true
    }
}

/// Tracks one foreground list request while the view keeps its visible rows.
enum ForegroundListReload {
    case idle
    case awaitingAccountRows
    case awaitingFirstSnapshot(UUID)
    case streaming(UUID)
    case failed(any Error)

    var isLoading: Bool {
        switch self {
        case .awaitingAccountRows, .awaitingFirstSnapshot: true
        case .idle, .streaming, .failed: false
        }
    }

    var error: (any Error)? {
        if case let .failed(error) = self {
            return error
        }
        return nil
    }

    func owns(_ request: UUID) -> Bool {
        switch self {
        case let .awaitingFirstSnapshot(id), let .streaming(id): id == request
        case .idle, .awaitingAccountRows, .failed: false
        }
    }

    mutating func receivedSnapshot(_ request: UUID) {
        if case let .awaitingFirstSnapshot(id) = self, id == request {
            self = .streaming(request)
        }
    }

    mutating func finish(_ request: UUID) {
        if owns(request) {
            self = .idle
        }
    }
}

import Foundation

@MainActor
enum SharedCoders {
    static let encoder = JSONEncoder()
    static let decoder = JSONDecoder()
}

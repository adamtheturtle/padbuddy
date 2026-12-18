//
//  MCPActivityLog.swift
//  coderpad
//
//  A tiny, shared activity log for the in-app MCP server (#523). The headless `--mcp`
//  process is a separate launch from the running app, so it records what it does to a
//  small file in the shared container; the MCP Settings pane tails that file to show the
//  user the server is actually working (last launch, recent tool calls, the account it
//  served).
//
//  Privacy-light by design: it stores only the event time, the tool name, the account's
//  display name, and ok/error — never tool arguments or any candidate/pad content.
//
//  Concurrency: several MCP clients can each launch their own `--mcp` process. Appends,
//  trims, and clears are wrapped in an advisory file lock so the GUI never rewrites the
//  log from an old snapshot while a headless process is appending (#763).
//

import ActivityHistory
import Foundation
import os

/// One recorded MCP server event. `launch` marks a `--mcp` process starting; `call` marks
/// one tool invocation.
nonisolated struct MCPActivityEntry: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case launch
        case call
    }

    let id: UUID
    let time: Date
    let kind: Kind
    /// The tool name for a `call`, nil for a `launch`.
    let tool: String?
    /// The display name of the account served, when known.
    let account: String?
    /// Whether a `call` succeeded; nil for a `launch`.
    let succeeded: Bool?
    /// A short, sanitized reason for a failed `call` (first line, capped) so the
    /// activity view can say *why* a tool errored, not just that it did (#688).
    /// Never tool arguments or result payloads; nil on success, for launches, and
    /// for entries written before the field existed.
    var failureReason: String?

    /// The entry with its free-text fields re-bounded.
    ///
    /// Writes are already sanitized (#1758), but the log is a plain file in a
    /// shared container: anything that corrupts or edits it out of band can put
    /// arbitrarily long tool or account strings in front of the renderer, which
    /// then expands the layout and re-does the work on every three-second poll
    /// (#2553). Applying the same caps on read means the view can only ever be
    /// handed values it can display.
    var bounded: Self {
        Self(id: id, time: time, kind: kind,
             tool: MCPActivityLog.sanitizedField(tool, cap: 64),
             account: MCPActivityLog.sanitizedField(account, cap: 100),
             succeeded: succeeded,
             failureReason: failureReason.flatMap(MCPActivityLog.sanitizedReason))
    }
}

/// Reads and writes the MCP activity log. All members are `nonisolated` so the headless
/// server (which runs off the main actor) can append from any context.
nonisolated enum MCPActivityLog {
    static let maxEntries = 30
    private static let logger = Logger(subsystem: "com.coderpad.app", category: "mcp-activity")
    private static let fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appending(path: "com.coderpad.app/mcp-activity.jsonl")

    static func history(at url: URL, now: Date = Date()) -> ActivityHistory<MCPActivityEntry> {
        let cutoff = now.addingTimeInterval(-retention)
        let latest = now.addingTimeInterval(maxFutureClockSkew)
        return ActivityHistory(url: url, limit: maxEntries) { entry in
            guard entry.time >= cutoff, entry.time <= latest else { return nil }

            return entry.bounded
        }
    }

    // MARK: - Writing (headless server)

    /// Record a `--mcp` process launch serving `account` (its display name, or nil).
    /// A no-op while the server toggle is off: a headless process that was already
    /// running when the user disabled the feature must stop recording too (#1761).
    static func recordLaunch(account: String?) {
        guard UserDefaults.standard.bool(forKey: MCPServer.enabledDefaultsKey) else { return }

        append(MCPActivityEntry(id: UUID(), time: Date(), kind: .launch, tool: nil,
                                account: sanitizedField(account, cap: 100),
                                succeeded: nil, failureReason: nil))
    }

    /// Record one tool call: its name, the account served, whether it succeeded,
    /// and - for failures - a short sanitized reason (#688). A no-op while the
    /// server toggle is off (#1761).
    static func recordCall(tool: String, account: String?, succeeded: Bool, failureReason: String? = nil) {
        guard UserDefaults.standard.bool(forKey: MCPServer.enabledDefaultsKey) else { return }

        append(MCPActivityEntry(id: UUID(), time: Date(), kind: .call,
                                tool: sanitizedField(tool, cap: 64),
                                account: sanitizedField(account, cap: 100),
                                succeeded: succeeded,
                                failureReason: failureReason.flatMap(sanitizedReason)))
    }

    private static func append(_ entry: MCPActivityEntry) {
        guard let fileURL else { return }

        do {
            try history(at: fileURL).append(entry)
        } catch {
            logger.error("Could not record MCP activity: \(error)")
        }
    }

    static func sanitizedField(_ value: String?, cap: Int) -> String? {
        guard let value else { return nil }

        let firstLine = value.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        let cleaned = String(firstLine.unicodeScalars.filter(isSafeLogScalar))
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? nil : String(cleaned.prefix(cap))
    }

    /// Reduces an error text to a log-safe summary: the first non-empty line,
    /// capped at 120 characters. Error texts are validation/HTTP messages, but the
    /// cap keeps any verbose server body from ballooning the log or echoing
    /// response payloads into it.
    static func sanitizedReason(_ text: String) -> String? {
        // Walk to the first non-empty line directly: splitting the whole failure text
        // (which can be a full HTTP/HTML body) allocates every line just to keep one (#2245).
        var start = text.startIndex
        while start < text.endIndex {
            let end = text[start...].firstIndex(of: "\n") ?? text.endIndex
            let line = text[start ..< end].trimmingCharacters(in: .whitespaces)
            let cleaned = String(line.unicodeScalars.filter(isSafeLogScalar))
                .trimmingCharacters(in: .whitespaces)
            if !cleaned.isEmpty {
                return String(cleaned.prefix(120))
            }
            guard end < text.endIndex else { break }

            start = text.index(after: end)
        }
        return nil
    }

    /// Controls can alter a JSONL record and format scalars such as bidi overrides
    /// can make its rendered meaning differ from the stored text.
    private static func isSafeLogScalar(_ scalar: Unicode.Scalar) -> Bool {
        !CharacterSet.controlCharacters.contains(scalar)
            && scalar.properties.generalCategory != .format
    }

    // MARK: - Reading (app)

    /// How long entries are retained. The log stores account display names in a
    /// shared on-disk file, and a low-use install must not preserve them
    /// indefinitely — anything older is dropped when loading or appending (#1145).
    static let retention: TimeInterval = 30 * 24 * 60 * 60
    /// Small wall-clock skew is harmless; timestamps beyond it are corrupt remote
    /// input and must not pin privacy-sensitive activity indefinitely.
    static let maxFutureClockSkew: TimeInterval = 5 * 60

    static func loadWithDiagnosticsIfReadable() -> ActivityHistory<MCPActivityEntry>.Snapshot? {
        guard let fileURL else { return nil }

        return try? history(at: fileURL).load()
    }

    static func clear() {
        guard let fileURL else { return }

        do {
            try history(at: fileURL).clear()
        } catch {
            logger.error("Could not clear MCP activity: \(error)")
        }
    }
}

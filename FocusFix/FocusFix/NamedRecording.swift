import Foundation

// A saved interval references its source segment so naming and export never change capture IDs.
nonisolated struct NamedRecording: Identifiable, Hashable {
    let source: SavedSession
    let assignment: WorkAssignment
    let workPeriodID: UUID
    let start: Double
    let end: Double

    var id: String { "\(source.id):\(start):\(end)" }
    var title: String {
        [assignment.projectName, assignment.taskTitle].compactMap { $0 }.joined(separator: " · ")
    }
    var startedAt: Date { source.startedAt.addingTimeInterval(start - (source.recordingContract?.elapsedOrigin ?? 0)) }

    static func parts(in session: SavedSession) throws -> [Self] {
        guard let contract = session.recordingContract, contract.finalized,
              try SessionStorage.contains(WorkAssignmentJournal.filename, in: session.folder) else { return [] }
        let journal = try WorkAssignmentJournal.load(from: session.folder)
        var parts: [Self] = []
        for (index, change) in journal.changes.enumerated() {
            guard change.assignment.projectID != nil, change.assignment.projectName != nil else { continue }
            let next = index + 1 < journal.changes.count ? journal.changes[index + 1].elapsed : contract.observedThrough
            for context in contract.intervals where context.context == .work {
                let start = max(change.elapsed, context.start, contract.elapsedOrigin)
                let end = min(next, context.end ?? contract.observedThrough, contract.observedThrough)
                guard start < end else { continue }
                parts.append(Self(source: session, assignment: change.assignment, workPeriodID: context.logicalID,
                                  start: start, end: end))
            }
        }
        return parts
    }

    var exportName: String {
        let safeCharacters = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\\\:"))
        let safe = title.components(separatedBy: safeCharacters).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let basename = String(safe.prefix(68))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return "\(basename.isEmpty ? "FocusFix recording" : basename) [\(formatter.string(from: startedAt))]"
    }

    func export(to destination: URL, root: URL) throws -> URL {
        try SessionFiles.validate(source.folder, in: root, active: nil)
        let resolved = destination.resolvingSymlinksInPath().standardizedFileURL
        let storage = root.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.path != storage.path, !resolved.path.hasPrefix(storage.path + "/") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }

        let manager = FileManager.default
        let stage = manager.temporaryDirectory.appendingPathComponent("focusfix-part-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: stage) }
        let data = stage.appendingPathComponent("recording", isDirectory: true)
        try manager.createDirectory(at: data, withIntermediateDirectories: false)

        try SessionStorage.withFolder(source.folder) { folder in
            let names = try SessionStorage.names(in: folder)
            for name in DailyTimeline.csvTables.keys.sorted() where names.contains(name) {
                try writeCSV(folder.appendingPathComponent(name), to: data.appendingPathComponent(name))
            }
            for name in ["reminders.jsonl", "study_check_ins.jsonl"] where names.contains(name) {
                try writeLog(folder.appendingPathComponent(name), to: data.appendingPathComponent(name))
            }
            if let contract = source.recordingContract, names.contains(ObservedCoverage.filename) {
                let bytes = try SessionStorage.data(ObservedCoverage.filename, in: folder, limit: 64 * 1024 * 1024)
                let coverage = try JSONDecoder().decode(ObservedCoverage.self, from: bytes)
                let slices = try coverage.slices(origin: contract.elapsedOrigin, through: contract.observedThrough)
                let clipped = slices.compactMap { slice -> [String: Any]? in
                    let low = max(start, slice.start), high = min(end, slice.end)
                    guard low < high else { return nil }
                    return ["start": low, "end": high, "phase": slice.phase.rawValue]
                }
                try JSONSerialization.data(withJSONObject: clipped, options: [.sortedKeys])
                    .write(to: data.appendingPathComponent("coverage_slices.json"))
            }
        }

        let manifest: [String: Any] = [
            "format": "focusfix.recording_part.v1", "part_id": id, "source_session_id": source.id,
            "recording_id": source.recordingContract?.recordingID.uuidString as Any? ?? NSNull(),
            "segment_id": source.recordingContract?.segmentID.uuidString as Any? ?? NSNull(),
            "work_period_id": workPeriodID.uuidString, "project": assignment.projectName as Any? ?? NSNull(),
            "task": assignment.taskTitle as Any? ?? NSNull(),
            "project_id": assignment.projectID?.uuidString as Any? ?? NSNull(),
            "task_id": assignment.taskID?.uuidString as Any? ?? NSNull(),
            "started_at_utc": startedAt.ISO8601Format(), "start_elapsed_seconds": start,
            "end_elapsed_seconds": end, "source_elapsed_origin": source.recordingContract?.elapsedOrigin ?? 0,
            "range_rule": "Start inclusive, end exclusive. Movement rows crossing either boundary are omitted. Source elapsed times are preserved."
        ]
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            .write(to: data.appendingPathComponent("part.json"))
        let archive = stage.appendingPathComponent("part.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = stage
        process.arguments = ["-q", "-X", "-r", archive.path, "recording"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }

        let name = exportName
        var output = resolved.appendingPathComponent(name + ".zip")
        var suffix = 2
        while manager.fileExists(atPath: output.path) {
            output = resolved.appendingPathComponent("\(name) (\(suffix)).zip")
            suffix += 1
        }
        try manager.copyItem(at: archive, to: output)
        return output
    }

    private func writeCSV(_ source: URL, to destination: URL) throws {
        let reader = try TimelineRecords(source)
        guard let header = try reader.next(csv: true) else { return }
        let columns = try TimelineRecords.cells(header)
        guard let timestamp = columns.firstIndex(where: { ["elapsed_seconds", "answered_elapsed_seconds", "start_seconds"].contains($0) })
        else { throw RecordingContract.Invalid.contract }
        let movementEnd = source.lastPathComponent == "mouse_movement.csv" ? columns.firstIndex(of: "end_seconds") : nil
        _ = FileManager.default.createFile(atPath: destination.path, contents: nil)
        let file = try FileHandle(forWritingTo: destination)
        defer { try? file.close() }
        try file.write(contentsOf: Data((header + "\n").utf8))
        while let row = try reader.next(csv: true) {
            try Task.checkCancellation()
            guard !row.isEmpty else { continue }
            let cells = try TimelineRecords.cells(row)
            guard cells.count == columns.count, let time = Double(cells[timestamp]), time.isFinite
            else { throw RecordingContract.Invalid.contract }
            guard start <= time, time < end else { continue }
            if let movementEnd {
                guard let upper = Double(cells[movementEnd]), upper.isFinite else { throw RecordingContract.Invalid.contract }
                guard upper <= end else { continue }
            }
            try file.write(contentsOf: Data((row + "\n").utf8))
        }
    }

    private func writeLog(_ source: URL, to destination: URL) throws {
        let reader = try TimelineRecords(source)
        let timeKey = source.lastPathComponent == "reminders.jsonl" ? "effectiveElapsed" : "elapsed"
        _ = FileManager.default.createFile(atPath: destination.path, contents: nil)
        let file = try FileHandle(forWritingTo: destination)
        defer { try? file.close() }
        while let row = try reader.next() {
            try Task.checkCancellation()
            guard !row.isEmpty else { continue }
            let node = try DailyExportJSON.parse(row)
            guard let raw = node.at([timeKey])?.scalar?.text, let time = Double(raw), time.isFinite
            else { throw RecordingContract.Invalid.contract }
            if start <= time && time < end { try file.write(contentsOf: Data((row + "\n").utf8)) }
        }
    }
}

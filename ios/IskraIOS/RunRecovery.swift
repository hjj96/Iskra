import Combine
import Foundation
import IskraCore

struct SavedCampaignRun: Codable, Sendable {
    let checkpoint: BattleCheckpoint
    let history: BuildShowcaseHistory
}

// The replay task finishes mutating Battle before transferring it to the main actor.
// BattleScene owns it from that point onward.
struct RestoredCampaignRun: @unchecked Sendable {
    let saved: SavedCampaignRun
    let battle: Battle
}

struct CampaignSaveFile: Sendable {
    let url: URL
    private static let maximumFileBytes = 48 * 1024 * 1024

    static var local: Self {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Iskra", isDirectory: true)
        #if DEBUG
        if let scope = ProcessInfo.processInfo.environment["ISKRA_UI_CHECKPOINT_NAMESPACE"],
           let id = UUID(uuidString: scope) {
            return Self(url: directory.appendingPathComponent("UITests", isDirectory: true)
                .appendingPathComponent(id.uuidString + ".json"))
        }
        #endif
        return Self(url: directory.appendingPathComponent("unfinished-sortie.json"))
    }

    func load() throws -> SavedCampaignRun? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, (1...Self.maximumFileBytes).contains(size) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        return try JSONDecoder().decode(SavedCampaignRun.self, from: bytes)
    }

    func write(_ run: SavedCampaignRun) throws {
        let data = try JSONEncoder().encode(run)
        guard data.count <= Self.maximumFileBytes else { throw CocoaError(.fileWriteOutOfSpace) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    func remove() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
    }
}

@MainActor
final class RunRecovery: ObservableObject {
    @Published private(set) var offer: SavedCampaignRun?
    @Published private(set) var isRestoring = false
    @Published private(set) var warning: String?

    private let file: CampaignSaveFile
    private let disk = DispatchQueue(label: "iskra.campaign-recovery", qos: .utility)
    private var lastWritten: SavedCampaignRun?
    private var activeID: UUID?
    private var revision = 0
    private var writtenRevision = 0
    private var restoreJob: Task<RestoredCampaignRun, Error>?
    private var restoreToken: UUID?

    init(file: CampaignSaveFile = .local) {
        self.file = file
        do {
            offer = try file.load()
            lastWritten = offer
        } catch {
            warning = "Сохранённая вылазка недоступна."
        }
    }

    func tracks(_ id: UUID) -> Bool { activeID == id }

    func begin(_ id: UUID) {
        activeID = id
        offer = nil
        lastWritten = nil
        warning = nil
        // Drain queued writes from an older run before making room for the new one.
        do { try disk.sync { try file.remove() } }
        catch { warning = "Не удалось очистить прежнее сохранение." }
    }

    func save(_ run: SavedCampaignRun, immediately: Bool) {
        guard activeID == run.checkpoint.runID else { return }
        revision += 1
        let revision = revision
        let file = file
        if immediately {
            let success = disk.sync { (try? file.write(run)) != nil }
            didWrite(run, revision: revision, success: success)
        } else {
            disk.async { [weak self] in
                let success = (try? file.write(run)) != nil
                Task { @MainActor in
                    self?.didWrite(run, revision: revision, success: success)
                }
            }
        }
    }

    private func didWrite(_ run: SavedCampaignRun, revision: Int, success: Bool) {
        guard activeID == run.checkpoint.runID, revision > writtenRevision else { return }
        writtenRevision = revision
        if success {
            lastWritten = run
            warning = nil
        } else {
            warning = "Не удалось сохранить вылазку."
        }
    }

    func finish(_ id: UUID, settled: Bool) {
        guard activeID == id else { return }
        activeID = nil
        // A crash between UserDefaults.set and disk persistence must leave a way
        // to retry. The saved receipt is checked on the next launch.
        if settled {
            lastWritten = nil
            warning = nil
        } else {
            offer = lastWritten
        }
    }

    func discardSettled(_ id: UUID) {
        guard offer?.checkpoint.runID == id else { return }
        offer = nil
        lastWritten = nil
        try? disk.sync { try file.remove() }
    }

    func restore() async -> RestoredCampaignRun? {
        guard let offer, !isRestoring else { return nil }
        warning = nil
        let token = UUID()
        restoreToken = token
        isRestoring = true
        let job = Task.detached(priority: .userInitiated) {
            let battle = try offer.checkpoint.restore()
            try Task.checkCancellation()
            return RestoredCampaignRun(saved: offer, battle: battle)
        }
        restoreJob = job
        let result = await job.result
        guard restoreToken == token else { return nil }
        clearRestoreJob()
        switch result {
        case .success(let restored): return restored
        case .failure(is CancellationError): return nil
        case .failure:
            warning = "Не удалось восстановить вылазку."
            return nil
        }
    }

    func acceptRestored(_ run: SavedCampaignRun) -> Bool {
        guard offer?.checkpoint.runID == run.checkpoint.runID else { return false }
        activeID = run.checkpoint.runID
        lastWritten = run
        offer = nil
        return true
    }

    func cancelRestore() {
        restoreJob?.cancel()
        clearRestoreJob()
    }

    private func clearRestoreJob() {
        restoreJob = nil
        restoreToken = nil
        isRestoring = false
    }
}

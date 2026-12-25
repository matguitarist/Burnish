import BurnishKit
import DownloadKit
import Foundation
import LogKitUI

/// Whether Restore can be used on this Mac, and its download.
@Observable
final class RestoreSetup {
    enum State: Equatable {
        case missing
        /// Nil until the server answers.
        case downloading(DownloadProgress?)
        case installed
    }

    /// Snapshots set it themselves.
    var state: State
    /// Why the last download stopped, until the next one.
    private(set) var problem: String?
    let model: RestoreModel
    private let log: LogStore
    private var task: Task<Void, Never>?

    init(folder: URL, log: LogStore) {
        model = RestoreModel(folder: folder)
        self.log = log
        state = model.isInstalled ? .installed : .missing
    }

    var isInstalled: Bool { state == .installed }
    var isDownloading: Bool { if case .downloading = state { true } else { false } }
    /// The model and one picture take close to 8 GB.
    static let hasEnoughMemory = ProcessInfo.processInfo.physicalMemory > 15_000_000_000

    /// A download that was stopped goes on from where it was.
    var isStarted: Bool { state == .missing && model.bytesOnDisk > 0 }

    func download() {
        guard state == .missing else { return }
        problem = nil
        state = .downloading(nil)
        log.post(.info, "Downloading the Restore model", source: "Restore", detail: RestoreModel.page.absoluteString)
        task = Task {
            let (steps, step) = AsyncStream.makeStream(of: DownloadProgress.self, bufferingPolicy: .bufferingNewest(1))
            let watcher = Task { for await value in steps where isDownloading { state = .downloading(value) } }
            defer { step.finish(); watcher.cancel() }
            do {
                try await model.download { step.yield($0) }
                state = .installed
                log.post(.info, "The Restore model is ready", source: "Restore")
            } catch {
                state = .missing
                guard !Task.isCancelled else { return }
                problem = Self.message(for: error)
                log.post(.error, "The Restore model didn't download", source: "Restore", detail: "\(error)")
            }
        }
    }

    /// What is downloaded is kept.
    func stop() { task?.cancel() }

    func remove() {
        stop()
        do {
            try model.remove()
            state = .missing
            problem = nil
            log.post(.info, "Removed the Restore model", source: "Restore")
        } catch {
            problem = String(localized: "Burnish can’t delete the files of Restore. Try again after a restart.")
            log.post(.error, "Couldn't remove the Restore model", source: "Restore", detail: "\(error)")
        }
    }

    static func message(for error: any Error) -> String {
        switch error {
        case RestoreModel.Failure.notEnoughSpace(let needed):
            String(localized: "There isn’t enough free space on the disk. Restore needs \(needed.bytesText) more.")
        case let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .timedOut, .dataNotAllowed].contains(error.code):
            String(localized: "The download stopped: this Mac isn’t connected to the internet. The other methods work without it.")
        case DownloadError.checksumMismatch:
            String(localized: "The download was damaged. Try again.")
        default:
            String(localized: "The download stopped. Try again later.")
        }
    }
}

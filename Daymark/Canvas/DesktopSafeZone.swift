import CoreGraphics
import Darwin
import Foundation

enum DesktopIconSpace: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case none
    case oneColumn
    case twoColumns

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .none: return "Full"
        case .oneColumn: return "1 Col"
        case .twoColumns: return "2 Cols"
        }
    }
}

enum DesktopSafeZone {
    static let columnWidthPoints: Double = 124.0
    static let slotHeightPoints: Double = 108.0
    static let maxAutoColumns: Int = 3

    /// Computes horizontal points to reserve on the right edge of a display so macOS Desktop icons
    /// stay visible over the static gradient instead of colliding with the dashboard container.
    nonisolated static func rightReservePoints(
        mode: DesktopIconSpace,
        desktopItemCount: Int,
        visibleHeight: Double,
        isPrimaryDisplay: Bool
    ) -> Double {
        switch mode {
        case .none:
            return 0
        case .oneColumn:
            return isPrimaryDisplay ? columnWidthPoints : 0
        case .twoColumns:
            return isPrimaryDisplay ? columnWidthPoints * 2.0 : 0
        case .auto:
            guard isPrimaryDisplay, desktopItemCount > 0 else { return 0 }
            let usableHeight = max(200.0, visibleHeight - 44.0)
            let rowsPerColumn = max(1, Int(floor(usableHeight / slotHeightPoints)))
            let neededColumns = Int(ceil(Double(desktopItemCount) / Double(rowsPerColumn)))
            let clampedColumns = min(maxAutoColumns, max(1, neededColumns))
            return Double(clampedColumns) * columnWidthPoints
        }
    }

    nonisolated static func countVisibleDesktopItems(
        at directoryURL: URL? = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
    ) -> Int {
        guard let directoryURL else { return 0 }
        do {
            let contents = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.isHiddenKey],
                options: [.skipsHiddenFiles]
            )
            return contents.reduce(into: 0) { count, url in
                let isHidden = (try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? false
                if !isHidden {
                    count += 1
                }
            }
        } catch {
            return 0
        }
    }
}

@MainActor
final class DesktopDirectoryMonitor {
    private var source: DispatchSourceFileSystemObject?
    private var debounceTask: Task<Void, Never>?
    private var onChange: (Int) -> Void = { _ in }
    private(set) var currentItemCount: Int = 0

    func start(onChange: @escaping (Int) -> Void) {
        self.onChange = onChange
        currentItemCount = DesktopSafeZone.countVisibleDesktopItems()

        guard source == nil,
              let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else {
            return
        }

        let fd = open(desktopURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: .main
        )

        dispatchSource.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleRecount()
            }
        }

        dispatchSource.setCancelHandler {
            close(fd)
        }

        self.source = dispatchSource
        dispatchSource.resume()
    }

    func stop() {
        debounceTask?.cancel()
        debounceTask = nil
        source?.cancel()
        source = nil
    }

    func refreshNow() -> Int {
        let count = DesktopSafeZone.countVisibleDesktopItems()
        currentItemCount = count
        return count
    }

    private func scheduleRecount() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            let updated = DesktopSafeZone.countVisibleDesktopItems()
            if updated != self.currentItemCount {
                self.currentItemCount = updated
                self.onChange(updated)
            }
        }
    }
}

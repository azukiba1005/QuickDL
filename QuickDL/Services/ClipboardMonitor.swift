import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class ClipboardMonitor {
    var detectedURL: String?

    private let settings: AppSettings
    private var lastChangeCount: Int
    private var dismissedURLs: Set<String> = []
    private var timerTask: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
        self.lastChangeCount = NSPasteboard.general.changeCount
    }

    func startMonitoring(isAlreadyQueued: @escaping @MainActor (String) -> Bool) {
        timerTask?.cancel()
        lastChangeCount = NSPasteboard.general.changeCount

        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(800))
                guard let self else { return }
                self.pollClipboard(isAlreadyQueued: isAlreadyQueued)
            }
        }
    }

    func stopMonitoring() {
        timerTask?.cancel()
        timerTask = nil
    }

    func dismissCurrent() {
        if let current = detectedURL {
            dismissedURLs.insert(current)
        }
        detectedURL = nil
    }

    func markConsumed(_ url: String) {
        dismissedURLs.insert(url)
        if detectedURL == url {
            detectedURL = nil
        }
    }

    private func pollClipboard(isAlreadyQueued: @MainActor (String) -> Bool) {
        guard settings.clipboardAutoDetect else {
            if detectedURL != nil {
                detectedURL = nil
            }
            lastChangeCount = NSPasteboard.general.changeCount
            return
        }

        let currentCount = NSPasteboard.general.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount

        guard let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              !raw.contains("\n"),
              DownloadQueueManager.isValidSupportedURL(raw) else {
            return
        }

        guard !dismissedURLs.contains(raw), !isAlreadyQueued(raw) else {
            return
        }

        detectedURL = raw
    }
}

import AppKit
import Foundation

@MainActor
public final class ClipboardMonitor {
    public var onChange: ((ClipboardSnapshot) -> Void)?
    public var shouldCapture: (() -> Bool)?
    public var isAppIgnored: ((String?) -> Bool)?
    /// When false, Universal Clipboard (`com.apple.is-remote-clipboard`) is skipped.
    public var shouldCaptureRemote: (() -> Bool)?

    private var timer: Timer?
    private var lastChangeCount: Int = -1
    private let interval: TimeInterval

    /// Universal Clipboard often advertises types before payload hydrates.
    /// Reading flavors too early can block waiting on Continuity — defer instead.
    private var pendingRemoteChangeCount: Int?
    private var pendingRemoteFirstSeen: Date?
    private var lastRemoteReadAttempt: Date?
    private let remoteHydrationTimeout: TimeInterval = 30
    private let remoteGraceBeforeRead: TimeInterval = 0.35
    private let remoteReadBackoff: TimeInterval = 0.85

    public init(interval: TimeInterval = 0.5) {
        self.interval = interval
    }

    public func start() {
        guard timer == nil else { return }
        lastChangeCount = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        clearPendingRemote()
    }

    public func ignoreCurrentPasteboard() {
        lastChangeCount = NSPasteboard.general.changeCount
        clearPendingRemote()
    }

    private func poll() {
        let board = NSPasteboard.general
        let changeCount = board.changeCount

        if let pending = pendingRemoteChangeCount, pending != changeCount {
            clearPendingRemote()
        }

        if changeCount != lastChangeCount {
            lastChangeCount = changeCount
            handleNewChange(board: board, changeCount: changeCount)
            return
        }

        // Same generation: keep trying to hydrate a pending remote item.
        if pendingRemoteChangeCount == changeCount {
            tryCapturePendingRemote(board: board, changeCount: changeCount)
        }
    }

    private func handleNewChange(board: NSPasteboard, changeCount: Int) {
        if shouldCapture?() == false {
            clearPendingRemote()
            return
        }

        if PasteboardMarkers.shouldSkipCapture(board) {
            clearPendingRemote()
            return
        }

        let isRemote = PasteboardMarkers.isRemoteClipboard(board)
        if isRemote {
            // Frontmost Mac app is unrelated to Continuity — never drop remote via ignore list.
            if shouldCaptureRemote?() == false {
                clearPendingRemote()
                return
            }
            pendingRemoteChangeCount = changeCount
            pendingRemoteFirstSeen = .now
            lastRemoteReadAttempt = nil
            tryCapturePendingRemote(board: board, changeCount: changeCount)
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        if isAppIgnored?(frontApp?.bundleIdentifier) == true {
            clearPendingRemote()
            return
        }

        emitIfPossible(from: board, isRemote: false, frontApp: frontApp)
    }

    private func tryCapturePendingRemote(board: NSPasteboard, changeCount: Int) {
        guard pendingRemoteChangeCount == changeCount else { return }
        guard let firstSeen = pendingRemoteFirstSeen else { return }

        let elapsed = Date().timeIntervalSince(firstSeen)
        if elapsed > remoteHydrationTimeout {
            clearPendingRemote()
            return
        }
        // Short grace so Continuity can attach providers before the first read.
        if elapsed < remoteGraceBeforeRead { return }

        // Avoid hammering flavor fetches every poll tick (each can block on Continuity).
        if let last = lastRemoteReadAttempt,
           Date().timeIntervalSince(last) < remoteReadBackoff {
            return
        }

        // Types list is cheap; wait until Continuity advertises usable content types.
        guard PasteboardMarkers.hasReadableContentTypes(board) else { return }

        lastRemoteReadAttempt = .now
        if emitIfPossible(from: board, isRemote: true, frontApp: nil) {
            clearPendingRemote()
        }
    }

    @discardableResult
    private func emitIfPossible(
        from board: NSPasteboard,
        isRemote: Bool,
        frontApp: NSRunningApplication?
    ) -> Bool {
        let source = ClipboardSource(
            bundleID: isRemote ? nil : frontApp?.bundleIdentifier,
            name: isRemote ? nil : frontApp?.localizedName,
            isFromRemoteDevice: isRemote
        )
        let string = board.string(forType: .string)
        let imageData = readImageData(from: board)

        if let imageData {
            let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let textIsJustFileName = trimmed.hasSuffix(".png")
                || trimmed.hasSuffix(".heic")
                || trimmed.hasSuffix(".jpg")
                || trimmed.hasSuffix(".jpeg")
                || trimmed.hasPrefix("Screenshot")
                || trimmed.hasPrefix("Знімок")
            if trimmed.isEmpty || textIsJustFileName {
                onChange?(ClipboardSnapshot(payload: .image(imageData), source: source))
                return true
            }
        }

        if let string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onChange?(ClipboardSnapshot(payload: .text(string), source: source))
            return true
        }

        if let imageData {
            onChange?(ClipboardSnapshot(payload: .image(imageData), source: source))
            return true
        }

        return false
    }

    private func clearPendingRemote() {
        pendingRemoteChangeCount = nil
        pendingRemoteFirstSeen = nil
        lastRemoteReadAttempt = nil
    }

    private func readImageData(from board: NSPasteboard) -> Data? {
        if let data = board.data(forType: .png) {
            return data
        }
        if let data = board.data(forType: .init("public.heic")),
           let png = pngData(fromImageData: data) {
            return png
        }
        if let data = board.data(forType: .init("public.jpeg")),
           let png = pngData(fromImageData: data) {
            return png
        }
        if let data = board.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: data),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        if board.canReadObject(forClasses: [NSImage.self], options: nil),
           let images = board.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let image = images.first,
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff) {
            return rep.representation(using: .png, properties: [:])
        }
        return nil
    }

    private func pngData(fromImageData data: Data) -> Data? {
        guard let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

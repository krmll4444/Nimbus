import AppKit
import XCTest
@testable import NimbusCore

final class ClipboardSnapshotTests: XCTestCase {
    func testTextFingerprintIsStable() {
        let a = ClipboardSnapshot.fingerprint(forText: "nimbus")
        let b = ClipboardSnapshot.fingerprint(forText: "nimbus")
        let c = ClipboardSnapshot.fingerprint(forText: "other")
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    func testImageFingerprintMatchesSamePixels() {
        let png = Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
        )!
        let a = ClipboardSnapshot.fingerprint(forImageData: png)
        let b = ClipboardSnapshot.fingerprint(forImageData: Data(png))
        XCTAssertEqual(a, b)
        XCTAssertTrue(a.hasPrefix("image-px:") || a.hasPrefix("image-bytes:"))
    }

    func testSnapshotCarriesSource() {
        let source = ClipboardSource(bundleID: "com.apple.Safari", name: "Safari")
        let snap = ClipboardSnapshot(payload: .text("hi"), source: source)
        XCTAssertEqual(snap.source?.bundleID, "com.apple.Safari")
        XCTAssertEqual(snap.source?.name, "Safari")
        XCTAssertFalse(snap.source?.isFromRemoteDevice == true)
    }

    func testSnapshotCarriesRemoteFlag() {
        let source = ClipboardSource(bundleID: nil, name: nil, isFromRemoteDevice: true)
        let snap = ClipboardSnapshot(payload: .text("hi"), source: source)
        XCTAssertTrue(snap.source?.isFromRemoteDevice == true)
    }

    func testPasteboardMarkersDetectRemoteType() {
        let board = NSPasteboard(name: .init("nimbus.tests.remote.\(UUID().uuidString)"))
        board.clearContents()
        board.setString("hello", forType: .string)
        board.addTypes([PasteboardMarkers.remoteClipboard], owner: nil)
        XCTAssertTrue(PasteboardMarkers.isRemoteClipboard(board))
        XCTAssertTrue(PasteboardMarkers.hasReadableContentTypes(board))
        board.releaseGlobally()
    }

    func testPasteboardMarkersRemoteWithoutPayloadHasNoReadableTypes() {
        let board = NSPasteboard(name: .init("nimbus.tests.remote.empty.\(UUID().uuidString)"))
        board.clearContents()
        board.setData(Data(), forType: PasteboardMarkers.remoteClipboard)
        XCTAssertTrue(PasteboardMarkers.isRemoteClipboard(board))
        // Marker alone should not count as readable content.
        XCTAssertFalse(PasteboardMarkers.hasReadableContentTypes(board))
        board.releaseGlobally()
    }
}

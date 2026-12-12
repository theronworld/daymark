import Foundation
import XCTest
@testable import Daymark

final class DesktopSafeZoneTests: XCTestCase {
    func testAutoReservesColumnsByDesktopItemCountAndHeight() {
        // Empty desktop -> 0 reserve
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(
                mode: .auto,
                desktopItemCount: 0,
                visibleHeight: 900,
                isPrimaryDisplay: true
            ),
            0,
            accuracy: 0.001
        )

        // 4 items fit in 1 column at 900pt visible height (floor((900 - 44)/108) = 7 rows)
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(
                mode: .auto,
                desktopItemCount: 4,
                visibleHeight: 900,
                isPrimaryDisplay: true
            ),
            DesktopSafeZone.columnWidthPoints,
            accuracy: 0.001
        )

        // 10 items require 2 columns
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(
                mode: .auto,
                desktopItemCount: 10,
                visibleHeight: 900,
                isPrimaryDisplay: true
            ),
            DesktopSafeZone.columnWidthPoints * 2.0,
            accuracy: 0.001
        )

        // Many items clamp to maxAutoColumns (3)
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(
                mode: .auto,
                desktopItemCount: 80,
                visibleHeight: 900,
                isPrimaryDisplay: true
            ),
            DesktopSafeZone.columnWidthPoints * 3.0,
            accuracy: 0.001
        )
    }

    func testExplicitAndSecondaryDisplayModes() {
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(mode: .none, desktopItemCount: 12, visibleHeight: 900, isPrimaryDisplay: true),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(mode: .oneColumn, desktopItemCount: 0, visibleHeight: 900, isPrimaryDisplay: true),
            DesktopSafeZone.columnWidthPoints,
            accuracy: 0.001
        )
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(mode: .twoColumns, desktopItemCount: 0, visibleHeight: 900, isPrimaryDisplay: true),
            DesktopSafeZone.columnWidthPoints * 2.0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            DesktopSafeZone.rightReservePoints(mode: .auto, desktopItemCount: 12, visibleHeight: 900, isPrimaryDisplay: false),
            0,
            accuracy: 0.001
        )
    }

    func testCountVisibleDesktopItemsSkipsHiddenFiles() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DaymarkDesktopTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try Data().write(to: tempDir.appendingPathComponent("Notes.txt"))
        try FileManager.default.createDirectory(at: tempDir.appendingPathComponent("Projects"), withIntermediateDirectories: true)
        try Data().write(to: tempDir.appendingPathComponent(".DS_Store"))

        XCTAssertEqual(DesktopSafeZone.countVisibleDesktopItems(at: tempDir), 2)
    }
}

import Foundation
import XCTest
@testable import Reefward

final class LegacyResidueTests: XCTestCase {
    func testUnimplementedUninstallFailsExplicitly() {
        let handler: any LegacyResidueHandling = FileSystemLegacyResidueHandler()
        let homeDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

        XCTAssertTrue(handler.inspect(homeDirectory: homeDirectory).isEmpty)
        XCTAssertThrowsError(try handler.uninstallLegacyPiArtifacts(homeDirectory: homeDirectory)) {
            XCTAssertEqual($0 as? FileSystemLegacyResidueHandler.Unavailable, .notImplemented)
        }
    }
}

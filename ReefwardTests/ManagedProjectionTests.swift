import Foundation
import XCTest
@testable import Reefward

final class ManagedProjectionTests: XCTestCase {
    func testUnimplementedReconciliationFailsExplicitly() {
        let reconciler: any ProjectionReconciling = FileSystemProjectionReconciler()
        let homeDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

        XCTAssertThrowsError(try reconciler.reconcile(desiredSkills: [], homeDirectory: homeDirectory)) {
            XCTAssertEqual($0 as? FileSystemProjectionReconciler.Unavailable, .notImplemented)
        }
    }
}

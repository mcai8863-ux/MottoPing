import XCTest
@testable import MottoPingCore

final class MottoDeepLinkTests: XCTestCase {
    func testMottoLinkOpensRequestedMotto() throws {
        let id = UUID()
        let url = try XCTUnwrap(URL(string: "mottoping://motto/\(id.uuidString)"))

        XCTAssertEqual(MottoDeepLinkDestination(url: url), .motto(id))
    }

    func testLibraryLinkOpensLibrary() throws {
        let url = try XCTUnwrap(URL(string: "mottoping://library"))

        XCTAssertEqual(MottoDeepLinkDestination(url: url), .library)
    }

    func testInvalidLinksAreRejected() throws {
        XCTAssertNil(MottoDeepLinkDestination(url: try XCTUnwrap(URL(string: "https://library"))))
        XCTAssertNil(MottoDeepLinkDestination(url: try XCTUnwrap(URL(string: "mottoping://motto/not-a-uuid"))))
    }
}

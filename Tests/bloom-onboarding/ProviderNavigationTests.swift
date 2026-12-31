import XCTest
@testable import LiveContainerSwiftUI

final class ProviderNavigationTests: XCTestCase {
    func testOnlyPresentationDestinations() {
        let expected: [(BloomProviderPage, String)] = [
            (.account, "account"), (.localIPA, "panel"), (.apps, "apps"),
            (.expiry, "apps"), (.renewal, "apps"), (.host, "renewHost"),
            (.memory, "ram"), (.network, "loopback"), (.help, "help")
        ]
        for (page, name) in expected {
            var presented = [String]()
            page.present { presented.append($0) }
            XCTAssertEqual(presented, [name])
        }
    }

    func testCatalogIsLimitedToAppPages() {
        XCTAssertEqual(BloomProviderPage.catalog("org.example.app")?.absoluteString,
                       "ashell://baristore%20open%20app.b3JnLmV4YW1wbGUuYXBw")
        for id in ["", "ipa", "org..example", "org.app/test", "org.app%20", "org.app;open", "org.app\n"] {
            XCTAssertNil(BloomProviderPage.catalog(id))
        }
    }
}

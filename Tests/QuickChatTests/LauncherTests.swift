import XCTest
@testable import QuickChat

final class LauncherTests: XCTestCase {
    func testUnexpectedPageReportsCountAsLoading() {
        XCTAssertEqual(PageState(reported: "ready"), .ready)
        XCTAssertEqual(PageState(reported: "signin"), .signIn)
        XCTAssertEqual(PageState(reported: "loading"), .loading)
        XCTAssertEqual(PageState(reported: nil), .loading)
        XCTAssertEqual(PageState(reported: true), .loading)
        XCTAssertEqual(PageState(reported: "Ready"), .loading)
    }

    func testOnlyChatGPTAndSignInPagesStayInThePanel() {
        for good in ["https://chatgpt.com/", "https://auth.openai.com/log-in", "https://accounts.google.com/o/oauth2",
                     "https://appleid.apple.com/auth"] {
            XCTAssertTrue(OverlayController.staysInPanel(URL(string: good)!), good)
        }
        for bad in ["http://chatgpt.com/", "https://chatgpt.com.evil.example/", "https://example.com/",
                    "https://evilchatgpt.com/", "file:///etc/passwd"] {
            XCTAssertFalse(OverlayController.staysInPanel(URL(string: bad)!), bad)
        }
    }

    func testFreshChatOnlyAfterLongHide() {
        let now = Date()
        XCTAssertFalse(OverlayController.wantsFreshChat(hiddenAt: nil, now: now))
        XCTAssertFalse(OverlayController.wantsFreshChat(hiddenAt: now.addingTimeInterval(-599), now: now))
        XCTAssertTrue(OverlayController.wantsFreshChat(hiddenAt: now.addingTimeInterval(-600), now: now))
    }
}

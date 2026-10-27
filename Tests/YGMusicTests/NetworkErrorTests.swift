import XCTest
@testable import YGMusic

final class NetworkErrorTests: XCTestCase {

    /// Solo la rete tiene il brano in caricamento: un errore vero del server lo ferma.
    func testNetworkErrorsKeepTheSong() {
        XCTAssertTrue(PlayerEngine.isNetworkError(URLError(.networkConnectionLost)))
        XCTAssertTrue(PlayerEngine.isNetworkError(URLError(.notConnectedToInternet)))
        XCTAssertTrue(PlayerEngine.isNetworkError(URLError(.timedOut)))
        XCTAssertTrue(PlayerEngine.isNetworkError(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)))
        XCTAssertFalse(PlayerEngine.isNetworkError(URLError(.badServerResponse)))
        XCTAssertFalse(PlayerEngine.isNetworkError(CocoaError(.fileReadCorruptFile)))
    }
}

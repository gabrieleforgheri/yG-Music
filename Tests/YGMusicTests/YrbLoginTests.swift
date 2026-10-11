import CryptoKit
import XCTest
@testable import YGMusic

final class YrbLoginTests: XCTestCase {

    /// La sfida è quella che il server ricalcola: SHA-256 del verifier, base64url senza "=".
    func testChallengeMatchesServerCheck() throws {
        let start = YrbLogin.start(deviceName: "iPhone di prova")
        let items = try XCTUnwrap(URLComponents(url: start.url, resolvingAgainstBaseURL: false)?.queryItems)
        let challenge = try XCTUnwrap(items.first { $0.name == "app" }?.value)
        XCTAssertEqual(challenge.count, 43)
        XCTAssertEqual(challenge, Data(SHA256.hash(data: Data(start.verifier.utf8))).base64URL)
        XCTAssertGreaterThanOrEqual(start.verifier.count, 43)
        XCTAssertNil(challenge.rangeOfCharacter(from: CharacterSet(charactersIn: "+/=")))
        XCTAssertEqual(items.first { $0.name == "nome" }?.value, "iPhone di prova")
        XCTAssertEqual(start.url.path, "/auth/login")
    }

    func testCodeOnlyFromOwnCallback() {
        XCTAssertEqual(YrbLogin.code(from: URL(string: "ygmusic://login?code=abc")!), "abc")
        XCTAssertNil(YrbLogin.code(from: URL(string: "ygmusic://altro?code=abc")!))
        XCTAssertNil(YrbLogin.code(from: URL(string: "https://login?code=abc")!))
    }
}

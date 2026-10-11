import XCTest
@testable import YGMusic

final class RuscelloClientTests: XCTestCase {

    /// L'API di yG Music porta le credenziali Subsonic, con un salt nuovo a ogni chiamata.
    func testURLCarriesSubsonicAuth() throws {
        let credentials = Credentials(baseURL: URL(string: "https://music.example")!, username: "nat", password: "segreta", serverType: "ruscello")
        let client = RuscelloClient(subsonic: SubsonicClient(credentials: credentials))
        let url = try XCTUnwrap(client.url("mix/mx-1", query: [URLQueryItem(name: "pagina", value: "2")]))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let value = { (name: String) in items.first { $0.name == name }?.value }
        XCTAssertEqual(url.path, "/app/api/mix/mx-1")
        XCTAssertEqual(value("u"), "nat")
        XCTAssertEqual(value("pagina"), "2")
        XCTAssertNil(value("p"), "mai la password in chiaro")
        XCTAssertEqual(value("t")?.count, 32)
        let other = try XCTUnwrap(client.url("io"))
        XCTAssertNotEqual(URLComponents(url: other, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "s" }?.value, value("s"))
    }
}

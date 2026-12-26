import XCTest
@testable import JournalKit

final class WeatherTests: XCTestCase {
    func testAnswers() {
        let answer = Data(#"{"current":{"time":"x","temperature_2m":12.3,"weather_code":61}}"#.utf8)
        XCTAssertEqual(Weather.parse(answer, fahrenheit: true), "Light rain, 54°F")
        XCTAssertEqual(Weather.parse(answer, fahrenheit: false), "Light rain, 12°C")
        XCTAssertNil(Weather.parse(Data("{}".utf8), fahrenheit: true))
        XCTAssertEqual(Weather.format(code: 0, celsius: -0.3, fahrenheit: false), "Clear, 0°C")
    }

    func testAddress() {
        XCTAssertEqual(
            Weather.address(latitude: 45.523064, longitude: -122.676483)?.absoluteString,
            "https://api.open-meteo.com/v1/forecast?latitude=45.523&longitude=-122.676&current=temperature_2m,weather_code"
        )
    }
}

import Foundation

/// Turns an answer of Open-Meteo into a short phrase such as "Light rain, 54°F", with the words of the Android app.
public enum Weather {
    /// What the weather codes of the WMO mean.
    public static func describe(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing drizzle"
        case 61: return "Light rain"
        case 63: return "Rain"
        case 65: return "Heavy rain"
        case 66, 67: return "Freezing rain"
        case 71: return "Light snow"
        case 73: return "Snow"
        case 75: return "Heavy snow"
        case 77: return "Snow grains"
        case 80, 81, 82: return "Rain showers"
        case 85, 86: return "Snow showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm with hail"
        default: return "Unknown conditions"
        }
    }

    public static func format(code: Int, celsius: Double, fahrenheit: Bool) -> String {
        let degrees = (fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()
        return "\(describe(code)), \(String(format: "%.0f", degrees == 0 ? 0 : degrees))°\(fahrenheit ? "F" : "C")"
    }

    /// Nil if the answer doesn't have what is needed.
    public static func parse(_ answer: Data, fahrenheit: Bool) -> String? {
        struct Answer: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let weather_code: Int
            }
            let current: Current
        }
        guard let current = try? JSONDecoder().decode(Answer.self, from: answer).current else { return nil }
        return format(code: current.weather_code, celsius: current.temperature_2m, fahrenheit: fahrenheit)
    }

    /// Only the place is in it, to about a hundred meters.
    public static func address(latitude: Double, longitude: Double) -> URL? {
        func text(_ degrees: Double) -> String { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), degrees) }
        return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(text(latitude))&longitude=\(text(longitude))&current=temperature_2m,weather_code")
    }

    /// Countries that show Fahrenheit.
    public static func usesFahrenheit(country: String) -> Bool { ["US", "BS", "BZ", "KY", "PW", "LR"].contains(country) }
}

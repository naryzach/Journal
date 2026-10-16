package com.naryzach.journal.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.roundToInt

/** Turns an Open-Meteo "current weather" answer into a short phrase such as "Light rain, 54°F". */
object Weather {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    /** WMO weather interpretation codes, as Open-Meteo reports them. */
    fun describe(code: Int): String = when (code) {
        0 -> "Clear"
        1 -> "Mostly clear"
        2 -> "Partly cloudy"
        3 -> "Overcast"
        45, 48 -> "Fog"
        51, 53, 55 -> "Drizzle"
        56, 57 -> "Freezing drizzle"
        61 -> "Light rain"
        63 -> "Rain"
        65 -> "Heavy rain"
        66, 67 -> "Freezing rain"
        71 -> "Light snow"
        73 -> "Snow"
        75 -> "Heavy snow"
        77 -> "Snow grains"
        80, 81, 82 -> "Rain showers"
        85, 86 -> "Snow showers"
        95 -> "Thunderstorm"
        96, 99 -> "Thunderstorm with hail"
        else -> "Unknown conditions"
    }

    fun format(code: Int, celsius: Double, fahrenheit: Boolean): String {
        val t = if (fahrenheit) "${(celsius * 9 / 5 + 32).roundToInt()}°F" else "${celsius.roundToInt()}°C"
        return "${describe(code)}, $t"
    }

    /** Parses `{"current":{"temperature_2m":12.3,"weather_code":61}}`; null if the answer doesn't have what we need. */
    fun parse(body: String, fahrenheit: Boolean): String? = runCatching {
        val current: JsonObject = json.parseToJsonElement(body).jsonObject["current"]?.jsonObject ?: return null
        val temp = current["temperature_2m"]?.jsonPrimitive?.doubleOrNull ?: return null
        val code = current["weather_code"]?.jsonPrimitive?.intOrNull ?: return null
        format(code, temp, fahrenheit)
    }.getOrNull()

    /** Countries that show Fahrenheit. */
    fun usesFahrenheit(country: String) = country in setOf("US", "BS", "BZ", "KY", "PW", "LR")
}

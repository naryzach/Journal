package com.naryzach.journal.data.net

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import androidx.core.content.ContextCompat
import com.naryzach.journal.core.Weather
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume

data class Place(val name: String, val latitude: Double, val longitude: Double)

/** Where the phone is right now, and what that place is called. Needs the location permission; asks no network service for the position itself. */
class PlaceFinder(private val context: Context) {
    fun hasPermission(): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    suspend fun current(): Place? {
        if (!hasPermission()) return null
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val providers = buildList {
            if (Build.VERSION.SDK_INT >= 31) add(LocationManager.FUSED_PROVIDER)
            add(LocationManager.NETWORK_PROVIDER); add(LocationManager.GPS_PROVIDER); add(LocationManager.PASSIVE_PROVIDER)
        }.filter { runCatching { lm.isProviderEnabled(it) }.getOrDefault(false) }
        if (providers.isEmpty()) return null

        // a fix from the last few minutes is plenty for "where was I when I wrote this"
        val cached = providers.mapNotNull { runCatching { lm.getLastKnownLocation(it) }.getOrNull() }
            .filter { System.currentTimeMillis() - it.time < 10 * 60_000 }.maxByOrNull { it.time }
        val loc = cached ?: withTimeoutOrNull(12_000) { fresh(lm, providers.first()) } ?: return null
        return Place(name(loc), loc.latitude, loc.longitude)
    }

    @SuppressLint("MissingPermission")
    private suspend fun fresh(lm: LocationManager, provider: String): Location? = suspendCancellableCoroutine { cont ->
        if (Build.VERSION.SDK_INT >= 30) {
            val signal = CancellationSignal()
            cont.invokeOnCancellation { signal.cancel() }
            lm.getCurrentLocation(provider, signal, Executors.newSingleThreadExecutor()) { cont.resume(it) }
        } else {
            @Suppress("DEPRECATION")
            lm.requestSingleUpdate(provider, { cont.resume(it) }, null)
        }
    }

    private suspend fun name(loc: Location): String = withContext(Dispatchers.IO) {
        val fallback = "%.4f, %.4f".format(Locale.US, loc.latitude, loc.longitude)
        if (!Geocoder.isPresent()) return@withContext fallback
        try {
            @Suppress("DEPRECATION")
            val a = Geocoder(context, Locale.getDefault()).getFromLocation(loc.latitude, loc.longitude, 1)?.firstOrNull() ?: return@withContext fallback
            listOfNotNull(a.locality ?: a.subAdminArea, a.adminArea ?: a.countryName).distinct().joinToString(", ").ifBlank { a.featureName ?: fallback }
        } catch (e: Exception) {
            fallback
        }
    }
}

/** Current conditions from Open-Meteo (free, no account). Only the coordinates are sent, and only when the person turned weather on. */
class WeatherClient(private val client: OkHttpClient = OkHttpClient.Builder().callTimeout(10, TimeUnit.SECONDS).build(), private val baseUrl: String = "https://api.open-meteo.com") {
    suspend fun current(lat: Double, lon: Double, fahrenheit: Boolean): String? = withContext(Dispatchers.IO) {
        try {
            val url = "$baseUrl/v1/forecast".toHttpUrl().newBuilder()
                .addQueryParameter("latitude", "%.3f".format(Locale.US, lat))
                .addQueryParameter("longitude", "%.3f".format(Locale.US, lon))
                .addQueryParameter("current", "temperature_2m,weather_code")
                .build()
            client.newCall(Request.Builder().url(url).header("User-Agent", "Journal-Android").build()).execute().use { r ->
                if (!r.isSuccessful) null else Weather.parse(r.body?.string().orEmpty(), fahrenheit)
            }
        } catch (e: Exception) {
            null
        }
    }
}

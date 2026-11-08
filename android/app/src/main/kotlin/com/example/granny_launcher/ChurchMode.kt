package com.example.granny_launcher

import android.Manifest
import android.app.AutomaticZenRule
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.service.notification.Condition
import android.service.notification.ConditionProviderService
import org.json.JSONArray
import org.json.JSONObject

/** Native authority for config and membership, shared by the UI and headless callbacks. */
object ChurchMode {
    val conditionId: Uri = Uri.parse("condition://com.example.granny_launcher/church-mode")

    private fun prefs(context: Context) = context.getSharedPreferences("church_mode", Context.MODE_PRIVATE)

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    private fun places(context: Context) = JSONArray(prefs(context).getString("places", "[]"))

    private fun hasPermission(
        context: Context,
        permission: String,
    ) = context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun locationGranted(context: Context) = hasPermission(context, Manifest.permission.ACCESS_FINE_LOCATION)

    fun backgroundGranted(context: Context) =
        Build.VERSION.SDK_INT < 29 ||
            hasPermission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION)

    fun locationEnabled(context: Context): Boolean {
        val location = context.getSystemService(LocationManager::class.java)
        return if (Build.VERSION.SDK_INT >= 28) {
            location.isLocationEnabled
        } else {
            location.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                location.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    // An old "inside" from before a reboot must not leave the phone silenced
    // while fresh initial enter/exit events are still being delivered.
    private fun resetAfterBoot(context: Context) {
        val preferences = prefs(context)
        val boot = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)
        if (preferences.getInt("boot", -2) != boot) {
            preferences
                .edit()
                .putInt("boot", boot)
                .putString("membership", "{}")
                .commit()
        }
    }

    private fun eligible(context: Context) =
        prefs(context).getBoolean("enabled", false) &&
            manager(context).isNotificationPolicyAccessGranted && locationGranted(context) &&
            backgroundGranted(context) && locationEnabled(context)

    @Synchronized
    fun isActive(context: Context): Boolean {
        resetAfterBoot(context)
        return ChurchPresence.isActive(eligible(context), configuredIds(context), membership(context))
    }

    private fun configuredIds(context: Context): Set<String> {
        val configured = places(context)
        return (0 until configured.length())
            .map {
                configured.getJSONObject(it).getString("geofenceId")
            }.toSet()
    }

    private fun membership(context: Context): Map<String, ChurchPresence.State> {
        val encoded = JSONObject(prefs(context).getString("membership", "{}"))
        return encoded.keys().asSequence().associateWith { id ->
            val state = encoded.getJSONObject(id)
            ChurchPresence.State(state.getBoolean("inside"), state.getLong("timestamp"))
        }
    }

    @Synchronized
    fun status(context: Context): Map<String, Any> {
        reconcile(context)
        return mapOf(
            "enabled" to prefs(context).getBoolean("enabled", false),
            "places" to places(context).toString(),
            "active" to isActive(context),
            "dndGranted" to manager(context).isNotificationPolicyAccessGranted,
            "locationGranted" to locationGranted(context),
            "backgroundGranted" to backgroundGranted(context),
            "locationEnabled" to locationEnabled(context),
        )
    }

    @Synchronized
    fun configure(
        context: Context,
        enabled: Boolean,
        encodedPlaces: String,
    ) {
        val configured = JSONArray(encodedPlaces)
        require(configured.length() <= 20) { "You can add up to 20 places." }
        require(!enabled || configured.length() > 0) { "Add a place first." }
        val ids = mutableSetOf<String>()
        val geofenceIds = mutableSetOf<String>()
        val retained = JSONObject()
        val membership = JSONObject(prefs(context).getString("membership", "{}"))
        for (i in 0 until configured.length()) {
            val place = configured.getJSONObject(i)
            val latitude = place.getDouble("latitude")
            val longitude = place.getDouble("longitude")
            val radius = place.getDouble("radius")
            val id = place.getString("id")
            val geofenceId = place.getString("geofenceId")
            require(place.getString("name").trim().isNotEmpty() && id.isNotEmpty())
            require(latitude.isFinite() && latitude in -90.0..90.0)
            require(longitude.isFinite() && longitude in -180.0..180.0)
            require(radius.isFinite() && radius in 150.0..5000.0)
            require(ids.add(id) && geofenceIds.add(geofenceId) && geofenceId.startsWith("church_"))
            if (enabled && membership.has(geofenceId)) retained.put(geofenceId, membership.get(geofenceId))
        }
        require(
            !enabled || (
                manager(context).isNotificationPolicyAccessGranted &&
                    locationGranted(context) && backgroundGranted(context) && locationEnabled(context)
            ),
        ) {
            "Allow DND and precise/background location, and turn on location services first."
        }
        check(
            prefs(context)
                .edit()
                .putBoolean("enabled", enabled)
                .putString("places", configured.toString())
                .putString("membership", retained.toString())
                .commit(),
        ) {
            "Could not save church mode."
        }
        reconcile(context)
    }

    @Synchronized
    fun transition(
        context: Context,
        ids: JSONArray,
        inside: Boolean,
        triggeredAt: Long,
    ) {
        resetAfterBoot(context)
        if (!prefs(context).getBoolean("enabled", false)) return
        val next =
            ChurchPresence.transition(
                configuredIds(context),
                membership(context),
                (0 until ids.length()).map { ids.getString(it) },
                inside,
                triggeredAt,
            )
        val encoded = JSONObject()
        next.forEach { (id, state) ->
            encoded.put(id, JSONObject().put("inside", state.inside).put("timestamp", state.timestamp))
        }
        check(prefs(context).edit().putString("membership", encoded.toString()).commit())
        reconcile(context)
    }

    @Synchronized
    fun reconcile(context: Context) {
        resetAfterBoot(context)
        val nm = manager(context)
        if (!nm.isNotificationPolicyAccessGranted) return
        val preferences = prefs(context)
        val id = preferences.getString("ruleId", null)
        val rule = id?.let { nm.getAutomaticZenRule(it) }
        val enabled = eligible(context)
        if (rule == null && enabled) {
            // No custom ZenPolicy: Android owns caller/alarm/notification exceptions.
            val created =
                nm.addAutomaticZenRule(
                    AutomaticZenRule(
                        "Church mode",
                        ComponentName(context, ChurchModeConditionProvider::class.java),
                        conditionId,
                        NotificationManager.INTERRUPTION_FILTER_PRIORITY,
                        true,
                    ),
                )
            check(preferences.edit().putString("ruleId", created).commit())
        } else if (rule != null && rule.isEnabled != enabled) {
            rule.isEnabled = enabled
            check(nm.updateAutomaticZenRule(id!!, rule)) { "Could not update church DND rule." }
        }
        if (enabled || rule != null) ChurchModeConditionProvider.publish(context)
    }
}

class ChurchModeConditionProvider : ConditionProviderService() {
    companion object {
        private var connected: ChurchModeConditionProvider? = null

        fun publish(context: Context) {
            val service = connected
            if (service != null) {
                service.sendState()
            } else {
                requestRebind(ComponentName(context, ChurchModeConditionProvider::class.java))
            }
        }
    }

    override fun onConnected() {
        connected = this
        sendState()
    }

    override fun onSubscribe(conditionId: Uri?) {
        if (conditionId == ChurchMode.conditionId) sendState()
    }

    override fun onUnsubscribe(conditionId: Uri?) = Unit

    override fun onDestroy() {
        if (connected === this) connected = null
        super.onDestroy()
    }

    private fun sendState() {
        notifyCondition(
            Condition(
                ChurchMode.conditionId,
                "At a church-mode place",
                "",
                "",
                0,
                if (ChurchMode.isActive(this)) Condition.STATE_TRUE else Condition.STATE_FALSE,
                Condition.FLAG_RELEVANT_ALWAYS,
            ),
        )
    }
}

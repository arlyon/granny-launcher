package com.example.granny_launcher

import android.Manifest.permission
import android.app.Notification
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CallLog.Calls
import android.provider.ContactsContract.PhoneLookup
import android.provider.Telephony
import android.provider.Telephony.Sms
import android.service.notification.StatusBarNotification
import android.telecom.TelecomManager
import android.telephony.PhoneNumberUtils
import android.util.AtomicFile
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

internal object InboxStore {
    val worker = Executors.newSingleThreadExecutor()
    private val cutoff get() = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(30)

    private fun file(context: Context) = AtomicFile(File(context.noBackupFilesDir, "inbox.json"))

    private fun read(context: Context): JSONObject =
        try {
            JSONObject(file(context).readFully().decodeToString())
        } catch (_: FileNotFoundException) {
            JSONObject()
        }

    private fun save(
        context: Context,
        data: JSONObject,
    ) {
        val target = file(context)
        val out = target.startWrite()
        try {
            out.write(data.toString().encodeToByteArray())
            target.finishWrite(out)
        } catch (e: Exception) {
            target.failWrite(out)
            throw e
        }
    }

    private fun prune(data: JSONObject): Boolean {
        val keys =
            data
                .keys()
                .asSequence()
                .sortedByDescending { data.getJSONObject(it).getLong("time") }
                .toList()
        val stale = keys.filterIndexed { index, key -> index >= 500 || data.getJSONObject(key).getLong("time") < cutoff }
        stale.forEach { data.remove(it) }
        return stale.isNotEmpty()
    }

    fun capture(
        context: Context,
        item: StatusBarNotification,
    ) {
        worker.execute {
            try {
                val data = read(context)
                val thread = item.thread()
                if (item.postTime <= (data.optJSONObject(thread)?.optLong("time") ?: 0L)) return@execute
                data.put(thread, JSONObject(item.fields()))
                prune(data)
                save(context, data)
            } catch (_: Exception) {
                Log.w("Inbox", "Could not retain notification")
            }
        }
    }

    fun handled(
        context: Context,
        thread: String,
        time: Long,
    ) {
        val data = read(context)
        if ((data.optJSONObject(thread)?.optLong("time") ?: 0L) > time) return
        // Keep only a watermark so an older snapshot cannot revive a handled conversation.
        data.put(thread, JSONObject().put("time", time))
        prune(data)
        save(context, data)
    }

    private fun StatusBarNotification.fields(): Map<String, Any> =
        mapOf(
            "key" to key,
            "thread" to thread(),
            "package" to packageName,
            "time" to postTime,
            "title" to
                notification.extras
                    .getCharSequence(Notification.EXTRA_TITLE)
                    ?.toString()
                    .orEmpty()
                    .take(150),
            "body" to
                notification.extras
                    .getCharSequence(Notification.EXTRA_TEXT)
                    ?.toString()
                    .orEmpty()
                    .take(512),
            "number" to senderNumber().orEmpty(),
            "kind" to if (notification.category == "missed_call") "missed" else "chat",
        )

    private fun history(
        context: Context,
        calls: Boolean,
        rows: MutableList<MutableMap<String, Any>>,
        texts: MutableMap<String, MutableList<Long>>,
    ): Boolean {
        val needed = if (calls) permission.READ_CALL_LOG else permission.READ_SMS
        if (context.checkSelfPermission(needed) != PackageManager.PERMISSION_GRANTED) return false
        val uri = if (calls) Calls.CONTENT_URI else Sms.CONTENT_URI
        val columns = if (calls) arrayOf(Calls.NUMBER, Calls.TYPE, Calls.DATE) else arrayOf(Sms.ADDRESS, Sms.TYPE, Sms.DATE, Sms.BODY)
        val resolved = mutableSetOf<String>()
        return try {
            context.contentResolver.query(uri, columns, "date >= ?", arrayOf(cutoff.toString()), "date DESC")?.use { cursor ->
                while (cursor.moveToNext() && cursor.position < 1000) {
                    val raw = cursor.getString(0).orEmpty()
                    val number = normalise(raw)
                    val type = cursor.getInt(1)
                    val time = cursor.getLong(2)
                    val kind = if (calls) "call" else "sms"
                    val thread = "$kind:${number.ifEmpty { time.toString() }}"
                    val incoming = if (calls) type == Calls.MISSED_TYPE else type == Sms.MESSAGE_TYPE_INBOX
                    if (!calls && incoming) {
                        val body = cursor.getString(3).orEmpty().take(512)
                        if (body.isNotBlank()) texts.getOrPut(body) { mutableListOf() }.add(time)
                    }
                    if (thread in resolved) continue
                    if (!incoming) {
                        if (if (calls) type == Calls.OUTGOING_TYPE || type == Calls.INCOMING_TYPE else type == Sms.MESSAGE_TYPE_SENT) {
                            resolved.add(thread)
                        }
                        continue
                    }
                    if (!resolved.add(thread)) continue
                    rows.add(
                        mutableMapOf(
                            "thread" to thread,
                            "kind" to kind,
                            "number" to number,
                            "time" to time,
                            "title" to raw.ifBlank { "Unknown caller" },
                            "body" to if (calls) "Missed call" else cursor.getString(3).orEmpty().take(512),
                        ),
                    )
                }
                true
            } ?: false
        } catch (_: SecurityException) {
            false
        }
    }

    private fun normalise(raw: String): String {
        if (raw.any { it.isLetter() }) return raw
        return PhoneNumberUtils.normalizeNumber(raw)
    }

    private fun contact(
        context: Context,
        number: String,
    ): Pair<String, String>? {
        if (number.isBlank() || number.any { it.isLetter() } ||
            context.checkSelfPermission(permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED
        ) {
            return null
        }
        val uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
        return try {
            context.contentResolver.query(uri, arrayOf(PhoneLookup._ID, PhoneLookup.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.count == 1 && c.moveToFirst()) c.getString(0) to c.getString(1).orEmpty() else null
            }
        } catch (_: SecurityException) {
            null
        }
    }

    fun snapshot(context: Context): Map<String, Any> {
        val data = read(context)
        if (prune(data)) save(context, data)
        val rows = mutableListOf<MutableMap<String, Any>>()
        val texts = mutableMapOf<String, MutableList<Long>>()
        val calls = history(context, true, rows, texts)
        val sms = history(context, false, rows, texts)
        val listener = MyNotificationListener.instance
        val active =
            listener
                ?.activeNotifications
                .orEmpty()
                .filter { it.user == android.os.Process.myUserHandle() && !it.summary() }
                .associateBy { it.key }
        val dialer = context.getSystemService(TelecomManager::class.java)?.defaultDialerPackage
        val smsApp = Telephony.Sms.getDefaultSmsPackage(context)
        for (row in rows) {
            val source = if (row["kind"] == "call") dialer else smsApp
            if (source != null) row["package"] = source
        }
        if (listener != null) {
            for (thread in data.keys()) {
                val saved = data.getJSONObject(thread)
                if (!saved.has("key")) continue
                val row =
                    saved
                        .keys()
                        .asSequence()
                        .associateWith { saved.get(it) }
                        .toMutableMap()
                if (calls && row["package"] == dialer && row["kind"] == "missed") continue
                // The default SMS app can also deliver RCS. Suppress only matching SMS previews.
                if (sms && row["package"] == smsApp) {
                    val times = texts[saved.getString("body")].orEmpty()
                    if (times.any { kotlin.math.abs(it - saved.getLong("time")) < 60000L }) continue
                }
                active[saved.getString("key")]?.takeIf { it.postTime == saved.getLong("time") }?.let {
                    row["live"] = true
                }
                rows.add(row)
            }
            active.values.filterNot { it.isMessage() }.forEach {
                val row = it.fields().toMutableMap()
                row["kind"] = "alert"
                row["dismiss"] = it.isClearable
                rows.add(row)
            }
        }
        val labels = mutableMapOf<String, String>()
        val contacts = mutableMapOf<String, Pair<String, String>?>()
        for (row in rows) {
            val pkg = row["package"] as? String
            if (pkg != null) {
                row["app"] =
                    labels.getOrPut(pkg) {
                        try {
                            context.packageManager.getApplicationLabel(context.packageManager.getApplicationInfo(pkg, 0)).toString()
                        } catch (_: PackageManager.NameNotFoundException) {
                            pkg
                        }
                    }
            }
            if (row["kind"] == "alert") continue
            val number = normalise(row["number"].toString())
            row["number"] = number
            contacts.getOrPut(number) { contact(context, number) }?.let { (id, name) ->
                row["contact"] = id
                if (name.isNotEmpty()) row["name"] = name
            }
            row["handled"] = data.optJSONObject(row["thread"].toString())?.takeUnless { it.has("key") }?.optLong("time") ?: 0L
        }
        return mapOf("rows" to rows, "connected" to (listener != null), "calls" to calls, "sms" to sms)
    }
}

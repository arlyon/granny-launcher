package com.example.granny_launcher

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import org.json.JSONArray

/** Not exported: only this app's headless callback and system broadcasts can reach it. */
class ChurchModeReceiver : BroadcastReceiver() {
    override fun onReceive(
        context: Context,
        intent: Intent,
    ) {
        try {
            if (intent.action == "com.example.granny_launcher.CHURCH_GEOFENCE") {
                val ids = intent.getStringExtra("ids") ?: return
                if (!intent.hasExtra("inside") || !intent.hasExtra("triggeredAt")) return
                ChurchMode.transition(
                    context,
                    JSONArray(ids),
                    intent.getBooleanExtra("inside", false),
                    intent.getLongExtra("triggeredAt", 0),
                )
            } else {
                ChurchMode.reconcile(context)
            }
        } catch (e: RuntimeException) {
            // A revoked permission or unavailable system service must not crash
            // the receiver process. Keep the failure visible to diagnostics.
            Log.e("ChurchMode", "Could not update church-mode DND", e)
        }
    }
}

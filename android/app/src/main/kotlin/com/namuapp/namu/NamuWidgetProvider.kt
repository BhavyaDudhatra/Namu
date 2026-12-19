package com.namuapp.namu

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/// Home-screen widget showing headline ledger figures from the JSON
/// snapshot written by the Flutter side (`namu_widget.json`).
class NamuWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
    }

    private fun buildViews(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_namu)
        val state = readState(context)
        val net = state.optLong("netPaise", 0)
        val receivable = state.optLong("receivablePaise", 0)
        val payable = state.optLong("payablePaise", 0)
        val overdue = state.optLong("overduePaise", 0)
        val updatedAt = state.optString("updatedAt", "")

        views.setTextViewText(R.id.widget_net, formatPaiseSigned(net))
        views.setTextViewText(R.id.widget_receivable, formatPaise(receivable))
        views.setTextViewText(R.id.widget_payable, formatPaise(payable))
        views.setTextViewText(
            R.id.widget_overdue,
            if (overdue > 0) "${formatPaise(overdue)} overdue" else "Nothing overdue",
        )
        views.setTextViewText(
            R.id.widget_updated,
            if (updatedAt.isEmpty()) "" else "Updated ${shortDate(updatedAt)}",
        )
        views.setContentDescription(
            R.id.widget_root,
            "NAMU balance ${formatPaiseSigned(net)}. " +
                "To get back ${formatPaise(receivable)}. " +
                "To repay ${formatPaise(payable)}.",
        )
        views.setOnClickPendingIntent(R.id.widget_root, openPendingIntent(context, "namu://home"))
        views.setOnClickPendingIntent(R.id.widget_receive, openPendingIntent(context, "namu://receive"))
        views.setOnClickPendingIntent(R.id.widget_add, openPendingIntent(context, "namu://add"))
        return views
    }

    private fun openPendingIntent(context: Context, data: String): PendingIntent {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(data)).apply {
            setComponent(ComponentName(context, MainActivity::class.java))
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            data.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun readState(context: Context): JSONObject {
        return try {
            val file = File(context.filesDir, "app_flutter/namu_widget.json")
            if (!file.exists()) {
                JSONObject()
            } else {
                JSONObject(file.readText())
            }
        } catch (_: Exception) {
            JSONObject()
        }
    }

    private fun shortDate(iso: String): String {
        return try {
            val parsed = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).parse(iso)
            if (parsed == null) return ""
            SimpleDateFormat("dd-MM-yyyy", Locale.US).format(parsed as Date)
        } catch (_: Exception) {
            ""
        }
    }

    private fun formatPaise(paise: Long): String {
        val rupees = paise / 100
        val remainder = kotlin.math.abs(paise % 100)
        val grouped = groupIndian(kotlin.math.abs(rupees))
        return "₹$grouped.${remainder.toString().padStart(2, '0')}"
    }

    private fun formatPaiseSigned(paise: Long): String {
        val sign = when {
            paise > 0 -> "+"
            paise < 0 -> "-"
            else -> ""
        }
        return "$sign${formatPaise(kotlin.math.abs(paise))}"
    }

    private fun groupIndian(value: Long): String {
        val digits = value.toString()
        if (digits.length <= 3) return digits
        val tail = digits.takeLast(3)
        var head = digits.dropLast(3)
        val parts = mutableListOf<String>()
        while (head.length > 2) {
            parts.add(0, head.takeLast(2))
            head = head.dropLast(2)
        }
        if (head.isNotEmpty()) parts.add(0, head)
        return (parts + tail).joinToString(",")
    }
}

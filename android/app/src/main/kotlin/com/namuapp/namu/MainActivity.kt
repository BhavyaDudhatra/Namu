package com.namuapp.namu

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.provider.ContactsContract
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required by local_auth for the biometric prompt.
class MainActivity : FlutterFragmentActivity(), MethodChannel.MethodCallHandler {
    companion object {
        private const val CONTACT_CHANNEL = "namu/contacts"
        private const val SHORTCUT_CHANNEL = "namu/shortcuts"
        private const val WIDGET_CHANNEL = "namu/widget"
        private const val REQUEST_READ_CONTACTS = 1001
    }

    private var contactChannel: MethodChannel? = null
    private var shortcutChannel: MethodChannel? = null
    private var pendingContactResult: MethodChannel.Result? = null
    private var pendingRoute: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureRoute(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureRoute(intent)
    }

    private fun captureRoute(intent: Intent?) {
        val data = intent?.dataString ?: return
        if (!data.startsWith("namu://")) return
        pendingRoute = data
        shortcutChannel?.invokeMethod("onShortcut", data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        contactChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CONTACT_CHANNEL,
        ).also { it.setMethodCallHandler(this) }
        shortcutChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SHORTCUT_CHANNEL,
        ).also { it.setMethodCallHandler(this) }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WIDGET_CHANNEL,
        ).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "queryContacts" -> queryContacts(result)
            "getInitialRoute" -> {
                result.success(pendingRoute)
                pendingRoute = null
            }
            "updateWidgets" -> {
                updateWidgets()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun updateWidgets() {
        val manager = AppWidgetManager.getInstance(this)
        val ids = manager.getAppWidgetIds(
            ComponentName(this, NamuWidgetProvider::class.java),
        )
        if (ids.isEmpty()) return
        val updateIntent = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).apply {
            setComponent(ComponentName(this@MainActivity, NamuWidgetProvider::class.java))
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        sendBroadcast(updateIntent)
    }

    private fun queryContacts(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_CONTACTS,
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(readContacts())
            return
        }
        pendingContactResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.READ_CONTACTS),
            REQUEST_READ_CONTACTS,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_READ_CONTACTS) return
        val pending = pendingContactResult ?: return
        pendingContactResult = null
        if (grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        ) {
            pending.success(readContacts())
            return
        }
        val permanentlyDenied = !ActivityCompat.shouldShowRequestPermissionRationale(
            this,
            Manifest.permission.READ_CONTACTS,
        )
        pending.success(
            mapOf(
                "granted" to false,
                "contacts" to emptyList<Map<String, Any?>>(),
                "message" to if (permanentlyDenied) {
                    "Contact access is blocked. Enable it in Android settings."
                } else {
                    "Contact access was not granted."
                },
            ),
        )
    }

    private fun readContacts(): Map<String, Any?> = try {
        val byContactId = LinkedHashMap<String, MutableMap<String, Any?>>()
        val resolver = contentResolver
        val phoneProjection = arrayOf(
            ContactsContract.CommonDataKinds.Phone.CONTACT_ID,
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            ContactsContract.CommonDataKinds.Phone.NUMBER,
        )
        resolver.query(
            ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
            phoneProjection,
            null,
            null,
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " ASC",
        )?.use { cursor ->
            val idIndex =
                cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.CONTACT_ID)
            val nameIndex =
                cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
            val phoneIndex =
                cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
            if (idIndex < 0 || nameIndex < 0 || phoneIndex < 0) return@use
            while (cursor.moveToNext()) {
                val id = cursor.getString(idIndex) ?: continue
                val name = cursor.getString(nameIndex)?.trim().orEmpty()
                if (name.isEmpty()) continue
                val phone = cursor.getString(phoneIndex)?.trim().orEmpty()
                val entry = byContactId.getOrPut(id) {
                    mutableMapOf(
                        "name" to name,
                        "phone" to null,
                        "email" to null,
                    )
                }
                if (entry["phone"] == null && phone.isNotEmpty()) {
                    entry["phone"] = phone
                }
            }
        }

        val emailProjection = arrayOf(
            ContactsContract.CommonDataKinds.Email.CONTACT_ID,
            ContactsContract.CommonDataKinds.Email.DATA,
        )
        resolver.query(
            ContactsContract.CommonDataKinds.Email.CONTENT_URI,
            emailProjection,
            null,
            null,
            null,
        )?.use { cursor ->
            val idIndex =
                cursor.getColumnIndex(ContactsContract.CommonDataKinds.Email.CONTACT_ID)
            val emailIndex =
                cursor.getColumnIndex(ContactsContract.CommonDataKinds.Email.DATA)
            if (idIndex < 0 || emailIndex < 0) return@use
            while (cursor.moveToNext()) {
                val id = cursor.getString(idIndex) ?: continue
                val entry = byContactId[id] ?: continue
                if (entry["email"] != null) continue
                val email = cursor.getString(emailIndex)?.trim().orEmpty()
                if (email.isNotEmpty()) entry["email"] = email
            }
        }

        val contacts = byContactId.values.map { entry ->
            mapOf(
                "name" to entry["name"],
                "phone" to entry["phone"],
                "email" to entry["email"],
            )
        }
        mapOf("granted" to true, "contacts" to contacts)
    } catch (error: Exception) {
        mapOf(
            "granted" to false,
            "contacts" to emptyList<Map<String, Any?>>(),
            "message" to "Could not read contacts: ${error.message}",
        )
    }
}

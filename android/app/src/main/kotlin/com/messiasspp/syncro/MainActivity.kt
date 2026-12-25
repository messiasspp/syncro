package com.messiasspp.syncro

import android.Manifest
import android.accounts.Account
import android.accounts.AccountManager
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val SYNC_CHANNEL = "com.messiasspp.syncro/google_calendar_sync"
        private const val CALENDAR_SCOPE = "oauth2:https://www.googleapis.com/auth/calendar"
        private const val NOTIFICATION_PERMISSION_REQ_CODE = 1002
        private const val CONTACT_PERMISSION_REQ_CODE = 1004
        private const val PICK_CONTACT_REQ_CODE = 1005
        private const val CREATE_DOCUMENT_REQ_CODE = 1006
        private const val OPEN_DOCUMENT_REQ_CODE = 1007
    }

    private var pendingContactResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null
    private var pendingSaveContent: String? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingOpenResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYNC_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestCalendarSync" -> {
                        val email = call.argument<String>("email")
                        requestNativeCalendarSync(email)
                        result.success(true)
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            pendingNotificationResult?.success(false)
                            pendingNotificationResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                NOTIFICATION_PERMISSION_REQ_CODE
                            )
                        } else {
                            result.success(true)
                        }
                    }
                    "showLocalNotification" -> {
                        val id = call.argument<Int>("id") ?: 101
                        val title = call.argument<String>("title") ?: "Syncro Alert"
                        val body = call.argument<String>("body") ?: ""
                        showNativeNotification(id, title, body)
                        result.success(true)
                    }
                    "scheduleReminder" -> {
                        val id = call.argument<Int>("id") ?: 301
                        val triggerAtMillis =
                            call.argument<Number>("triggerAtMillis")?.toLong() ?: 0L
                        val title = call.argument<String>("title") ?: "Syncro Reminder"
                        val body = call.argument<String>("body") ?: ""
                        ReminderScheduler.schedule(this, id, triggerAtMillis, title, body)
                        result.success(true)
                    }
                    "cancelReminder" -> {
                        val id = call.argument<Int>("id") ?: 301
                        ReminderScheduler.cancel(this, id)
                        result.success(true)
                    }
                    "canScheduleExactAlarms" -> {
                        result.success(ReminderScheduler.canScheduleExactAlarms(this))
                    }
                    "openExactAlarmSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            try {
                                val intent = Intent(
                                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                    Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            } catch (_: Exception) {
                            }
                        }
                        result.success(true)
                    }
                    "pickDeviceContact" -> {
                        pendingContactResult?.success(null)
                        pendingContactResult = result
                        if (ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.READ_CONTACTS
                            ) == PackageManager.PERMISSION_GRANTED
                        ) {
                            launchContactPicker()
                        } else {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.READ_CONTACTS),
                                CONTACT_PERMISSION_REQ_CODE
                            )
                        }
                    }
                    "saveDocument" -> {
                        val filename = call.argument<String>("filename") ?: "syncro_backup.json"
                        val mimeType = call.argument<String>("mimeType") ?: "application/json"
                        val content = call.argument<String>("content") ?: ""
                        pendingSaveResult?.success(null)
                        pendingSaveResult = result
                        pendingSaveContent = content
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = mimeType
                                putExtra(Intent.EXTRA_TITLE, filename)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, CREATE_DOCUMENT_REQ_CODE)
                        } catch (e: Exception) {
                            val res = pendingSaveResult
                            pendingSaveResult = null
                            pendingSaveContent = null
                            res?.error(
                                "SAVE_DOC_UNAVAILABLE",
                                e.message ?: "Unable to open Save dialog",
                                null
                            )
                        }
                    }
                    "openDocument" -> {
                        pendingOpenResult?.success(null)
                        pendingOpenResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, OPEN_DOCUMENT_REQ_CODE)
                        } catch (e: Exception) {
                            val res = pendingOpenResult
                            pendingOpenResult = null
                            res?.error(
                                "OPEN_DOC_UNAVAILABLE",
                                e.message ?: "Unable to open File picker",
                                null
                            )
                        }
                    }
                    "shareDocument" -> {
                        val filename = call.argument<String>("filename") ?: "syncro_backup.json"
                        val mimeType = call.argument<String>("mimeType") ?: "application/json"
                        val content = call.argument<String>("content") ?: ""
                        val subject = call.argument<String>("subject") ?: filename
                        try {
                            val exportDir = File(cacheDir, "exports").apply { mkdirs() }
                            val file = File(exportDir, filename)
                            file.writeText(content, Charsets.UTF_8)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                                type = mimeType
                                putExtra(Intent.EXTRA_STREAM, uri)
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                                clipData = ClipData.newRawUri(filename, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            val chooser = Intent.createChooser(sendIntent, subject)
                            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(chooser)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error(
                                "SHARE_DOC_ERROR",
                                e.message ?: "Unable to share file",
                                null
                            )
                        }
                    }
                    "acquireAccountToken" -> {
                        val email = call.argument<String>("email")
                        if (email.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Google account email is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            AccountManager.get(this).getAuthToken(
                                Account(email, "com.google"),
                                CALENDAR_SCOPE,
                                null,
                                this,
                                { future ->
                                    try {
                                        val bundle = future.result
                                        val token = bundle.getString(AccountManager.KEY_AUTHTOKEN)
                                        runOnUiThread {
                                            if (!token.isNullOrEmpty()) {
                                                result.success(token)
                                            } else {
                                                result.error(
                                                    "NO_TOKEN",
                                                    "No auth token returned for $email",
                                                    null
                                                )
                                            }
                                        }
                                    } catch (e: Exception) {
                                        runOnUiThread {
                                            result.error(
                                                "AUTH_ERROR",
                                                e.message ?: "Failed to acquire account token",
                                                null
                                            )
                                        }
                                    }
                                },
                                null
                            )
                        } catch (e: Exception) {
                            result.error(
                                "AUTH_ERROR",
                                e.message ?: "AccountManager failed to start token request",
                                null
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun enableVisibilityAndSyncForGoogleCalendars() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_CALENDAR) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        try {
            val values = ContentValues().apply {
                put(CalendarContract.Calendars.VISIBLE, 1)
                put(CalendarContract.Calendars.SYNC_EVENTS, 1)
            }
            contentResolver.update(
                CalendarContract.Calendars.CONTENT_URI,
                values,
                "${CalendarContract.Calendars.ACCOUNT_TYPE} = ? AND (${CalendarContract.Calendars.VISIBLE} = 0 OR ${CalendarContract.Calendars.SYNC_EVENTS} = 0)",
                arrayOf("com.google")
            )
        } catch (_: Exception) {
        }
    }

    private fun requestNativeCalendarSync(email: String?) {
        enableVisibilityAndSyncForGoogleCalendars()

        val extras = Bundle().apply {
            putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
            putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
        }
        val accounts = linkedSetOf<Account>()
        if (!email.isNullOrBlank() && email.contains("@")) {
            accounts.add(Account(email.trim(), "com.google"))
        }

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CALENDAR) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            try {
                contentResolver.query(
                    CalendarContract.Calendars.CONTENT_URI,
                    arrayOf(CalendarContract.Calendars.ACCOUNT_NAME),
                    "${CalendarContract.Calendars.ACCOUNT_TYPE} = ?",
                    arrayOf("com.google"),
                    null
                )?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val acctName = cursor.getString(0)
                        if (!acctName.isNullOrBlank()) {
                            accounts.add(Account(acctName, "com.google"))
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }

        if (accounts.isEmpty()) {
            ContentResolver.requestSync(null, CalendarContract.AUTHORITY, extras)
        } else {
            for (account in accounts) {
                ContentResolver.requestSync(account, CalendarContract.AUTHORITY, extras)
            }
        }

        Handler(Looper.getMainLooper()).postDelayed({
            enableVisibilityAndSyncForGoogleCalendars()
        }, 2500L)
    }

    private fun showNativeNotification(id: Int, title: String, body: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "syncro_smart_alerts"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "Syncro Smart Alerts",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Reminders and calendar conflict alerts"
            }
            manager.createNotificationChannel(channel)
        }
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()
        manager.notify(id, notification)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        enableHighRefreshRate()
    }

    private fun enableHighRefreshRate() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val currentDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            } ?: return

            val supportedModes = currentDisplay.supportedModes
            if (supportedModes.isNullOrEmpty()) return

            val activeMode = currentDisplay.mode
            // Pick the mode matching current resolution with the highest refresh rate (e.g. 120Hz)
            val highestRefreshMode = supportedModes
                .filter {
                    it.physicalWidth == activeMode.physicalWidth &&
                        it.physicalHeight == activeMode.physicalHeight
                }
                .maxByOrNull { it.refreshRate }
                ?: supportedModes.maxByOrNull { it.refreshRate }
                ?: return

            val layoutParams = window.attributes
            if (layoutParams.preferredDisplayModeId != highestRefreshMode.modeId ||
                layoutParams.preferredRefreshRate != highestRefreshMode.refreshRate
            ) {
                layoutParams.preferredDisplayModeId = highestRefreshMode.modeId
                layoutParams.preferredRefreshRate = highestRefreshMode.refreshRate
                window.attributes = layoutParams
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_PERMISSION_REQ_CODE) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            val res = pendingNotificationResult
            pendingNotificationResult = null
            res?.success(granted)
        } else if (requestCode == CONTACT_PERMISSION_REQ_CODE) {
            if (grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            ) {
                launchContactPicker()
            } else {
                val res = pendingContactResult
                pendingContactResult = null
                res?.error("PERMISSION_DENIED", "Contacts permission denied", null)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun launchContactPicker() {
        try {
            val intent = Intent(Intent.ACTION_PICK, ContactsContract.Contacts.CONTENT_URI)
            startActivityForResult(intent, PICK_CONTACT_REQ_CODE)
        } catch (e: Exception) {
            val res = pendingContactResult
            pendingContactResult = null
            res?.error(
                "PICKER_UNAVAILABLE",
                e.message ?: "Contact picker unavailable",
                null
            )
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_CONTACT_REQ_CODE) {
            val res = pendingContactResult
            pendingContactResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                res?.success(null)
            } else {
                res?.success(extractContactDetails(data.data!!))
            }
        } else if (requestCode == CREATE_DOCUMENT_REQ_CODE) {
            val res = pendingSaveResult
            val content = pendingSaveContent
            pendingSaveResult = null
            pendingSaveContent = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null || content == null) {
                res?.success(null)
                return
            }
            try {
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: contentResolver.openOutputStream(uri)
                    ?: throw IllegalStateException("Unable to open output stream for $uri")
                stream.use { it.write(content.toByteArray(Charsets.UTF_8)) }
                res?.success(
                    mapOf(
                        "displayName" to resolveDisplayName(uri),
                        "uri" to uri.toString()
                    )
                )
            } catch (e: Exception) {
                res?.error(
                    "SAVE_DOC_FAILED",
                    e.message ?: "Failed writing backup document",
                    null
                )
            }
        } else if (requestCode == OPEN_DOCUMENT_REQ_CODE) {
            val res = pendingOpenResult
            pendingOpenResult = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                res?.success(null)
                return
            }
            try {
                val text = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)
                    ?.use { it.readText() }
                    ?: throw IllegalStateException("Unable to read selected file")
                res?.success(
                    mapOf(
                        "content" to text,
                        "displayName" to resolveDisplayName(uri)
                    )
                )
            } catch (e: Exception) {
                res?.error(
                    "OPEN_DOC_FAILED",
                    e.message ?: "Failed reading selected file",
                    null
                )
            }
        }
    }

    private fun resolveDisplayName(uri: Uri): String {
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = cursor.getString(idx)?.trim()
                        if (!name.isNullOrEmpty()) return name
                    }
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment?.trim()?.takeIf { it.isNotEmpty() } ?: "syncro_backup"
    }

    private fun extractContactDetails(contactUri: Uri): Map<String, String?> {
        var contactId: String? = null
        var displayName: String? = null
        var mobilePhone: String? = null
        var fallbackPhone: String? = null
        var email: String? = null

        try {
            contentResolver.query(
                contactUri,
                arrayOf(
                    ContactsContract.Contacts._ID,
                    ContactsContract.Contacts.DISPLAY_NAME
                ),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idIdx = cursor.getColumnIndex(ContactsContract.Contacts._ID)
                    val nameIdx =
                        cursor.getColumnIndex(ContactsContract.Contacts.DISPLAY_NAME)
                    if (idIdx >= 0) contactId = cursor.getString(idIdx)
                    if (nameIdx >= 0) displayName = cursor.getString(nameIdx)
                }
            }

            val id = contactId
            if (!id.isNullOrBlank()) {
                contentResolver.query(
                    ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                    arrayOf(
                        ContactsContract.CommonDataKinds.Phone.NUMBER,
                        ContactsContract.CommonDataKinds.Phone.TYPE
                    ),
                    "${ContactsContract.CommonDataKinds.Phone.CONTACT_ID} = ?",
                    arrayOf(id),
                    null
                )?.use { phoneCursor ->
                    val numIdx = phoneCursor
                        .getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                    val typeIdx = phoneCursor
                        .getColumnIndex(ContactsContract.CommonDataKinds.Phone.TYPE)
                    while (phoneCursor.moveToNext()) {
                        val rawNum =
                            if (numIdx >= 0) phoneCursor.getString(numIdx)?.trim() else null
                        if (rawNum.isNullOrEmpty()) continue
                        if (fallbackPhone == null) fallbackPhone = rawNum
                        val phoneType =
                            if (typeIdx >= 0) phoneCursor.getInt(typeIdx) else -1
                        if (phoneType == ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE) {
                            mobilePhone = rawNum
                            break
                        }
                    }
                }

                contentResolver.query(
                    ContactsContract.CommonDataKinds.Email.CONTENT_URI,
                    arrayOf(ContactsContract.CommonDataKinds.Email.ADDRESS),
                    "${ContactsContract.CommonDataKinds.Email.CONTACT_ID} = ?",
                    arrayOf(id),
                    null
                )?.use { emailCursor ->
                    val addrIdx = emailCursor
                        .getColumnIndex(ContactsContract.CommonDataKinds.Email.ADDRESS)
                    while (emailCursor.moveToNext()) {
                        val rawEmail = if (addrIdx >= 0) {
                            emailCursor.getString(addrIdx)?.trim()
                        } else {
                            null
                        }
                        if (!rawEmail.isNullOrEmpty()) {
                            email = rawEmail
                            break
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }

        return mapOf(
            "name" to (displayName?.trim() ?: ""),
            "phone" to (mobilePhone ?: fallbackPhone),
            "email" to email
        )
    }
}

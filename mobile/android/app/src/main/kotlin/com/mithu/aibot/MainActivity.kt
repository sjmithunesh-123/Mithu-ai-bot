package com.mithu.aibot

import android.content.ContentValues
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.AlarmClock
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.mithu.ai/gallery"
    private val deviceControlChannelName = "com.mithu.ai/device_control"
    private val appPackages = mapOf(
        "whatsapp" to listOf("com.whatsapp"),
        "youtube" to listOf("com.google.android.youtube"),
        "chrome" to listOf("com.android.chrome"),
        "maps" to listOf("com.google.android.apps.maps")
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceControlChannelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "isAppInstalled" -> {
                            val app = call.argument<String>("app")
                            if (app == null || app !in setOf(
                                    "whatsapp", "youtube", "chrome", "camera", "maps", "phone"
                                )
                            ) {
                                result.error("invalid_app", "This app is not supported.", null)
                            } else {
                                result.success(isAppAvailable(app))
                            }
                        }
                        "openApp" -> {
                            val app = call.argument<String>("app")
                            if (app == null || app !in setOf(
                                    "whatsapp", "youtube", "chrome", "camera", "maps", "phone"
                                )
                            ) {
                                result.error("invalid_app", "This app is not supported.", null)
                            } else if (!openApp(app)) {
                                result.error("not_installed", "The app is not installed.", null)
                            } else {
                                result.success(true)
                            }
                        }
                        "openSettings" -> {
                            val setting = call.argument<String>("setting")
                            val intent = settingsIntent(setting)
                            if (intent == null) {
                                result.error("invalid_setting", "This settings shortcut is not supported.", null)
                            } else {
                                startSafeActivity(intent)
                                result.success(true)
                            }
                        }
                        "openDialer" -> {
                            val phoneNumber = call.argument<String>("phoneNumber")
                            if (phoneNumber == null ||
                                !Regex("^\\+?[0-9]{5,15}$").matches(phoneNumber)
                            ) {
                                result.error("invalid_phone", "Enter a valid phone number.", null)
                            } else {
                                startSafeActivity(
                                    Intent(
                                        Intent.ACTION_DIAL,
                                        Uri.fromParts("tel", phoneNumber, null)
                                    )
                                )
                                result.success(true)
                            }
                        }
                        "composeMessage" -> {
                            val phoneNumber = call.argument<String>("phoneNumber")
                            val message = call.argument<String>("message")
                            if (phoneNumber == null ||
                                !Regex("^\\+?[0-9]{5,15}$").matches(phoneNumber) ||
                                message.isNullOrBlank() ||
                                message.length > 500
                            ) {
                                result.error("invalid_message", "The phone number or message is invalid.", null)
                            } else {
                                val intent = Intent(
                                    Intent.ACTION_SENDTO,
                                    Uri.fromParts("smsto", phoneNumber, null)
                                ).putExtra("sms_body", message)
                                startSafeActivity(intent)
                                result.success(true)
                            }
                        }
                        "setAlarm" -> {
                            val hour = call.argument<Int>("hour")
                            val minute = call.argument<Int>("minute")
                            if (hour == null || hour !in 0..23 ||
                                minute == null || minute !in 0..59
                            ) {
                                result.error("invalid_alarm", "The alarm time is invalid.", null)
                            } else {
                                val intent = Intent(AlarmClock.ACTION_SET_ALARM)
                                    .putExtra(AlarmClock.EXTRA_HOUR, hour)
                                    .putExtra(AlarmClock.EXTRA_MINUTES, minute)
                                    .putExtra(AlarmClock.EXTRA_MESSAGE, "MITHU AI alarm")
                                startSafeActivity(intent)
                                result.success(true)
                            }
                        }
                        "adjustVolume" -> {
                            val direction = when (call.argument<String>("direction")) {
                                "up" -> AudioManager.ADJUST_RAISE
                                "down" -> AudioManager.ADJUST_LOWER
                                else -> {
                                    result.error("invalid_volume", "Only one volume step is supported.", null)
                                    return@setMethodCallHandler
                                }
                            }
                            val audioManager =
                                getSystemService(AUDIO_SERVICE) as AudioManager
                            audioManager.adjustStreamVolume(
                                AudioManager.STREAM_MUSIC,
                                direction,
                                AudioManager.FLAG_SHOW_UI
                            )
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: SecurityException) {
                    result.error("blocked", "Android blocked this device action.", null)
                } catch (error: ActivityNotFoundException) {
                    result.error("unavailable", "No installed app can handle this action.", null)
                } catch (error: IllegalArgumentException) {
                    result.error("invalid_request", "Android rejected this device action.", null)
                } catch (error: Exception) {
                    result.error("device_action_failed", "Android could not complete this action.", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "saveImage") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val bytes = call.argument<ByteArray>("bytes")
                val requestedName = call.argument<String>("name") ?: "mithu-image.png"
                val mimeType = call.argument<String>("mimeType") ?: "image/png"
                if (bytes == null || bytes.isEmpty()) {
                    result.error("invalid_image", "Image data is empty.", null)
                    return@setMethodCallHandler
                }
                val safeName = requestedName.replace(Regex("[^A-Za-z0-9._-]"), "_")
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val values = ContentValues().apply {
                            put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
                            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                            put(
                                MediaStore.Images.Media.RELATIVE_PATH,
                                "${Environment.DIRECTORY_PICTURES}/MITHU AI"
                            )
                            put(MediaStore.Images.Media.IS_PENDING, 1)
                        }
                        val uri = contentResolver.insert(
                            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                            values
                        ) ?: throw IllegalStateException("Could not create the gallery item.")
                        try {
                            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                                ?: throw IllegalStateException("Could not write the image.")
                            val ready = ContentValues().apply {
                                put(MediaStore.Images.Media.IS_PENDING, 0)
                            }
                            contentResolver.update(uri, ready, null, null)
                            result.success(uri.toString())
                        } catch (error: Exception) {
                            contentResolver.delete(uri, null, null)
                            throw error
                        }
                    } else {
                        val directory = getExternalFilesDir(Environment.DIRECTORY_PICTURES)
                            ?: throw IllegalStateException("Device storage is unavailable.")
                        val target = File(directory, safeName)
                        target.writeBytes(bytes)
                        result.success(target.absolutePath)
                    }
                } catch (error: Exception) {
                    result.error("save_failed", error.message ?: "Could not save the image.", null)
                }
            }
    }

    private fun isAppAvailable(app: String): Boolean = when (app) {
        "camera" -> canHandle(Intent(MediaStore.ACTION_IMAGE_CAPTURE))
        "phone" -> canHandle(Intent(Intent.ACTION_DIAL))
        else -> appPackages[app].orEmpty().any { packageName ->
                packageManager.getLaunchIntentForPackage(packageName) != null
            }
    }

    private fun openApp(app: String): Boolean {
        if (!isAppAvailable(app)) return false
        val intent = when (app) {
            "camera" -> Intent(MediaStore.ACTION_IMAGE_CAPTURE)
            "phone" -> Intent(Intent.ACTION_DIAL)
            else -> appPackages[app].orEmpty()
                .firstNotNullOfOrNull(packageManager::getLaunchIntentForPackage)
                ?: return false
        }
        startSafeActivity(intent)
        return true
    }

    private fun settingsIntent(setting: String?): Intent? {
        val action = when (setting) {
            "main" -> Settings.ACTION_SETTINGS
            "wifi" -> Settings.ACTION_WIFI_SETTINGS
            "bluetooth" -> Settings.ACTION_BLUETOOTH_SETTINGS
            "display" -> Settings.ACTION_DISPLAY_SETTINGS
            "sound" -> Settings.ACTION_SOUND_SETTINGS
            "location" -> Settings.ACTION_LOCATION_SOURCE_SETTINGS
            "app" -> Settings.ACTION_APPLICATION_SETTINGS
            else -> return null
        }
        return Intent(action)
    }

    private fun canHandle(intent: Intent): Boolean =
        packageManager.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY) != null

    private fun startSafeActivity(intent: Intent) {
        if (!canHandle(intent)) {
            throw ActivityNotFoundException("No installed application can handle the request.")
        }
        startActivity(intent)
    }
}

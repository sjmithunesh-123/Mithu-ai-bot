package com.mithu.aibot

import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.mithu.ai/gallery"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
}

package com.mostafanazar.nexora

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.mostafanazar.nexora/device"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setTorch" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                            result.error("UNSUPPORTED", "Torch requires Android 6.0 or higher.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
                            val cameraId = cameraManager.cameraIdList.firstOrNull { id ->
                                cameraManager.getCameraCharacteristics(id)
                                    .get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                            }
                            if (cameraId == null) {
                                result.error("UNAVAILABLE", "No camera flash available on this device.", null)
                            } else {
                                cameraManager.setTorchMode(cameraId, enabled)
                                result.success(enabled)
                            }
                        } catch (e: Exception) {
                            result.error("TORCH_ERROR", e.localizedMessage ?: "Failed to toggle flashlight.", null)
                        }
                    }
                    "openConnectivitySettings" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                Intent(Settings.Panel.ACTION_INTERNET_CONNECTIVITY)
                            } else {
                                Intent(Settings.ACTION_WIFI_SETTINGS)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.localizedMessage ?: "Could not open connectivity panel.", null)
                        }
                    }
                    "compressImage" -> {
                        val path = call.argument<String>("path")
                        val outputPath = call.argument<String>("outputPath")
                        val quality = call.argument<Int>("quality") ?: 80
                        val format = call.argument<String>("format") ?: "jpeg"
                        if (path == null || outputPath == null) {
                            result.error("INVALID_ARGS", "Missing path or outputPath", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val bitmap = BitmapFactory.decodeFile(path)
                                ?: throw IllegalArgumentException("Could not decode image file.")
                            val compressFormat = when (format.lowercase()) {
                                "png" -> Bitmap.CompressFormat.PNG
                                "webp" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                    Bitmap.CompressFormat.WEBP_LOSSY
                                } else {
                                    @Suppress("DEPRECATION")
                                    Bitmap.CompressFormat.WEBP
                                }
                                else -> Bitmap.CompressFormat.JPEG
                            }
                            val outFile = File(outputPath)
                            outFile.parentFile?.mkdirs()
                            FileOutputStream(outFile).use { out ->
                                bitmap.compress(compressFormat, quality.coerceIn(1, 100), out)
                            }
                            result.success(
                                mapOf(
                                    "path" to outFile.absolutePath,
                                    "size" to outFile.length(),
                                    "width" to bitmap.width,
                                    "height" to bitmap.height
                                )
                            )
                        } catch (e: Exception) {
                            result.error("COMPRESS_ERROR", e.localizedMessage ?: "Failed to compress image.", null)
                        }
                    }
                    "getMediaMetadata" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("INVALID_ARGS", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        val retriever = MediaMetadataRetriever()
                        try {
                            retriever.setDataSource(path)
                            val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
                            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
                            val bitrate = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toLongOrNull()
                            val mime = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE)
                            result.success(
                                mapOf(
                                    "durationMs" to durationMs,
                                    "width" to width,
                                    "height" to height,
                                    "bitrate" to bitrate,
                                    "mimeType" to mime
                                )
                            )
                        } catch (e: Exception) {
                            result.error("METADATA_ERROR", e.localizedMessage ?: "Failed to read media metadata.", null)
                        } finally {
                            try { retriever.release() } catch (_: Exception) {}
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}

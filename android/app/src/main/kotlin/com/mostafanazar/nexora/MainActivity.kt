package com.mostafanazar.nexora

import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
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
                    else -> result.notImplemented()
                }
            }
    }
}

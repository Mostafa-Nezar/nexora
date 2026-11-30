package com.mostafanazar.nexora

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.mostafanazar.nexora/device"
    private val btChannelName = "com.mostafanazar.nexora/bluetooth"
    private val btEventChannelName = "com.mostafanazar.nexora/bluetooth_events"
    private val btPermissionRequestCode = 9001

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var btEventSink: EventChannel.EventSink? = null
    private var btReceiverRegistered = false

    private val bluetoothAdapter: BluetoothAdapter? by lazy {
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        manager?.adapter
    }

    private val btReceiver = object : BroadcastReceiver() {
        @SuppressLint("MissingPermission")
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                BluetoothDevice.ACTION_FOUND -> {
                    val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    }
                    val rssi = intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, Short.MIN_VALUE).toInt()
                    if (device != null) {
                        val name = try { device.name } catch (_: SecurityException) { null }
                        val bonded = try { device.bondState == BluetoothDevice.BOND_BONDED } catch (_: SecurityException) { false }
                        val deviceType = try { device.type } catch (_: SecurityException) { BluetoothDevice.DEVICE_TYPE_UNKNOWN }
                        btEventSink?.success(
                            mapOf(
                                "event" to "device_found",
                                "name" to (name ?: ""),
                                "address" to device.address,
                                "rssi" to rssi,
                                "bonded" to bonded,
                                "deviceType" to deviceType
                            )
                        )
                    }
                }
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    btEventSink?.success(mapOf("event" to "discovery_finished"))
                }
                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> {
                    val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    }
                    val bondState = intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.BOND_NONE)
                    if (device != null) {
                        btEventSink?.success(
                            mapOf(
                                "event" to "bond_state_changed",
                                "address" to device.address,
                                "bondState" to bondState
                            )
                        )
                    }
                }
            }
        }
    }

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

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, btEventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    btEventSink = events
                    registerBtReceiver()
                }

                override fun onCancel(arguments: Any?) {
                    btEventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, btChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermissions" -> {
                        val perms = requiredBluetoothPermissions()
                        val missing = perms.filter {
                            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
                        }
                        if (missing.isEmpty()) {
                            result.success(true)
                        } else {
                            pendingPermissionResult = result
                            ActivityCompat.requestPermissions(this, missing.toTypedArray(), btPermissionRequestCode)
                        }
                    }
                    "startClassicDiscovery" -> {
                        val adapter = bluetoothAdapter
                        if (adapter == null || !adapter.isEnabled) {
                            result.error("BT_OFF", "Bluetooth adapter is not enabled.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            registerBtReceiver()
                            @SuppressLint("MissingPermission")
                            if (adapter.isDiscovering) {
                                adapter.cancelDiscovery()
                            }
                            @SuppressLint("MissingPermission")
                            val started = adapter.startDiscovery()
                            result.success(started)
                        } catch (e: SecurityException) {
                            result.error("PERMISSION_DENIED", e.localizedMessage ?: "Missing Bluetooth permissions.", null)
                        } catch (e: Exception) {
                            result.error("DISCOVERY_ERROR", e.localizedMessage ?: "Failed to start classic discovery.", null)
                        }
                    }
                    "stopClassicDiscovery" -> {
                        try {
                            @SuppressLint("MissingPermission")
                            bluetoothAdapter?.cancelDiscovery()
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "pairDevice" -> {
                        val address = call.argument<String>("address")
                        if (address == null) {
                            result.error("INVALID_ARGS", "Missing device address.", null)
                            return@setMethodCallHandler
                        }
                        val adapter = bluetoothAdapter
                        if (adapter == null || !adapter.isEnabled) {
                            result.error("BT_OFF", "Bluetooth adapter is not enabled.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            registerBtReceiver()
                            @SuppressLint("MissingPermission")
                            if (adapter.isDiscovering) {
                                adapter.cancelDiscovery()
                            }
                            val device = adapter.getRemoteDevice(address)
                            @SuppressLint("MissingPermission")
                            if (device.bondState == BluetoothDevice.BOND_BONDED) {
                                result.success("already_bonded")
                            } else {
                                @SuppressLint("MissingPermission")
                                val initiated = device.createBond()
                                result.success(if (initiated) "pairing_started" else "pairing_failed")
                            }
                        } catch (e: SecurityException) {
                            result.error("PERMISSION_DENIED", e.localizedMessage ?: "Missing Bluetooth connect permission.", null)
                        } catch (e: Exception) {
                            result.error("PAIR_ERROR", e.localizedMessage ?: "Failed to pair device.", null)
                        }
                    }
                    "shareViaBluetooth" -> {
                        val paths = call.argument<List<String>>("paths")
                        if (paths.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "No file paths provided.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val shareDir = File(cacheDir, "bt_share").apply { mkdirs() }
                            val uris = ArrayList<android.net.Uri>()
                            for (p in paths) {
                                val f = File(p)
                                if (f.exists()) {
                                    val staged = File(shareDir, f.name)
                                    if (f.canonicalPath != staged.canonicalPath) {
                                        f.copyTo(staged, overwrite = true)
                                    }
                                    val uri = androidx.core.content.FileProvider.getUriForFile(
                                        this,
                                        "$packageName.fileprovider",
                                        staged
                                    )
                                    uris.add(uri)
                                }
                            }
                            if (uris.isEmpty()) {
                                result.error("FILE_NOT_FOUND", "Selected files do not exist.", null)
                                return@setMethodCallHandler
                            }
                            val intent = if (uris.size == 1) {
                                Intent(Intent.ACTION_SEND).apply {
                                    type = "*/*"
                                    putExtra(Intent.EXTRA_STREAM, uris[0])
                                }
                            } else {
                                Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                                    type = "*/*"
                                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                                }
                            }
                            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            intent.setPackage("com.android.bluetooth")
                            try {
                                startActivity(intent)
                            } catch (_: Exception) {
                                // Fallback to chooser if com.android.bluetooth package differs on OEM
                                intent.setPackage(null)
                                startActivity(Intent.createChooser(intent, "Share via Bluetooth"))
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("BT_SHARE_ERROR", e.localizedMessage ?: "Failed to share via Bluetooth.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requiredBluetoothPermissions(): List<String> {
        val perms = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_SCAN)
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
        }
        perms.add(Manifest.permission.ACCESS_FINE_LOCATION)
        return perms
    }

    private fun registerBtReceiver() {
        if (!btReceiverRegistered) {
            val filter = IntentFilter().apply {
                addAction(BluetoothDevice.ACTION_FOUND)
                addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
                addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(btReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(btReceiver, filter)
            }
            btReceiverRegistered = true
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == btPermissionRequestCode) {
            val allGranted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPermissionResult?.success(allGranted)
            pendingPermissionResult = null
        }
    }

    override fun onDestroy() {
        if (btReceiverRegistered) {
            try {
                unregisterReceiver(btReceiver)
            } catch (_: Exception) {}
            btReceiverRegistered = false
        }
        super.onDestroy()
    }
}

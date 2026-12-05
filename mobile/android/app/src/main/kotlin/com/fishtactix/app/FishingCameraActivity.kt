package com.fishtactix.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.ImageReader
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.Gravity
import android.view.OrientationEventListener
import android.view.Surface
import android.view.TextureView
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import java.io.File
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/** The camera and sensor timestamps are measured in the same monotonic epoch. */
class FishingCameraActivity : Activity(), SensorEventListener, LocationListener {
    private data class Attitude(
        val timestamp: Long,
        val deviceToWorld: FloatArray,
        val errorRadians: Double,
    )

    private val handler = Handler(Looper.getMainLooper())
    private val attitudes = ArrayDeque<Attitude>()
    private val locations = ArrayDeque<Location>()
    private val sensors by lazy { getSystemService(SensorManager::class.java) }
    private val locationManager by lazy { getSystemService(LocationManager::class.java) }
    private lateinit var preview: TextureView
    private lateinit var captureButton: ImageButton
    private lateinit var heightSlider: SeekBar
    private lateinit var deviceOrientation: OrientationEventListener
    private var angle: Int? = null
    private var characteristics: CameraCharacteristics? = null
    private var camera: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var reader: ImageReader? = null
    private var previewSurface: Surface? = null
    private var previewSize: Size? = null
    private var active = false
    private var opening = false
    private var timedOut = false
    private var photo: Pair<Long, File>? = null
    private var captured: Pair<Long, Bundle?>? = null
    private val timeout = Runnable {
        timedOut = true
        completeIfReady()
        if (!isFinishing) failure()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        preview = TextureView(this)
        captureButton = ImageButton(this).apply {
            setImageResource(android.R.drawable.ic_menu_camera)
            contentDescription = intent.getStringExtra("capture_label")
            isEnabled = false
            setOnClickListener { takePhoto() }
        }
        val density = resources.displayMetrics.density
        val buttonSize = (64 * density).roundToInt()
        val padding = (12 * density).roundToInt()
        val heightLabel = intent.getStringExtra("height_label") ?: "Phone height above water"
        val heightValues = intent.getStringArrayListExtra("height_values")
        val heightText = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 16f
            gravity = Gravity.CENTER
            importantForAccessibility = android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        heightSlider = SeekBar(this).apply {
            max = 9
            progress = savedInstanceState?.getInt("height_step", 3) ?: 3
            minimumHeight = (48 * density).roundToInt()
            fun update(step: Int) {
                val value = heightValues?.getOrNull(step) ?: "${(step + 1) * 0.5} m"
                val label = "$heightLabel · $value"
                heightText.text = label
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    contentDescription = heightLabel
                    stateDescription = value
                } else {
                    contentDescription = label
                }
            }
            update(progress)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(view: SeekBar, step: Int, fromUser: Boolean) = update(step)
                override fun onStartTrackingTouch(view: SeekBar) = Unit
                override fun onStopTrackingTouch(view: SeekBar) = Unit
            })
        }
        setContentView(FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            addView(preview, FrameLayout.LayoutParams(-1, -1, Gravity.CENTER))
            addView(LinearLayout(this@FishingCameraActivity).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                setPadding(padding, padding, padding, padding)
                setBackgroundColor(0xCC000000.toInt())
                addView(heightText, LinearLayout.LayoutParams(-1, -2))
                addView(heightSlider, LinearLayout.LayoutParams(-1, -2))
                addView(captureButton, LinearLayout.LayoutParams(buttonSize, buttonSize))
            }, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        })
        preview.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) =
                openIfReady()
            override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
                closeCamera()
                return true
            }
            override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) =
                transformPreview(width, height)
            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {}
        }
        deviceOrientation = object : OrientationEventListener(this) {
            override fun onOrientationChanged(orientation: Int) {
                if (orientation != ORIENTATION_UNKNOWN) angle = ((orientation + 45) / 90 * 90) % 360
            }
        }
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), CAMERA_PERMISSION)
        } else {
            requestLocationPermission()
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putInt("height_step", heightSlider.progress)
        super.onSaveInstanceState(outState)
    }

    override fun onResume() {
        super.onResume()
        active = true
        deviceOrientation.enable()
        sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)?.let {
            sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME, handler)
        }
        listenForLocation()
        openIfReady()
    }

    override fun onPause() {
        active = false
        deviceOrientation.disable()
        sensors.unregisterListener(this)
        locationManager.removeUpdates(this)
        attitudes.clear()
        locations.clear()
        closeCamera()
        super.onPause()
    }

    private fun requestLocationPermission() {
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
            listenForLocation()
            openIfReady()
            return
        }
        requestPermissions(arrayOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ), LOCATION_PERMISSION)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        when (requestCode) {
            CAMERA_PERMISSION -> if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                requestLocationPermission()
            } else {
                failure()
            }
            LOCATION_PERMISSION -> {
                listenForLocation()
                openIfReady()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun listenForLocation() {
        if (!active ||
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED
        ) return
        try {
            locationManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 500L, 0f, this, Looper.getMainLooper())
        } catch (_: IllegalArgumentException) {
            // A phone without a GNSS provider can still take a photo.
        } catch (_: SecurityException) {
            // Permission can be revoked while the camera is open.
        }
    }

    override fun onLocationChanged(location: Location) {
        @Suppress("DEPRECATION")
        val mocked = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            location.isMock
        } else {
            location.isFromMockProvider
        }
        if (!active || mocked || !location.hasAccuracy() ||
            !location.accuracy.isFinite() || location.accuracy <= 0 ||
            !location.latitude.isFinite() || abs(location.latitude) > 90 ||
            !location.longitude.isFinite() || abs(location.longitude) > 180
        ) return
        locations.addLast(Location(location))
        while (locations.size > 16) locations.removeFirst()
    }

    override fun onSensorChanged(event: SensorEvent) {
        val error = event.values.getOrNull(4)?.toDouble() ?: return
        if (event.accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE || !(error >= 0 && error < PI / 2)) return
        val matrix = FloatArray(9)
        SensorManager.getRotationMatrixFromVector(matrix, event.values)
        attitudes.addLast(Attitude(event.timestamp, matrix, error))
        while (attitudes.size > 90) attitudes.removeFirst()
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {
        if (accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) attitudes.clear()
    }

    @SuppressLint("MissingPermission")
    private fun openIfReady() {
        if (!active || !preview.isAvailable || camera != null || opening ||
            checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED
        ) return
        val manager = getSystemService(CameraManager::class.java)
        try {
            val entry = manager.cameraIdList.asSequence()
                .map { it to manager.getCameraCharacteristics(it) }
                .firstOrNull { (_, item) ->
                    item.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
                } ?: return failure()
            characteristics = entry.second
            opening = true
            manager.openCamera(entry.first, object : CameraDevice.StateCallback() {
                override fun onOpened(device: CameraDevice) {
                    opening = false
                    if (!active) {
                        device.close()
                        return
                    }
                    camera = device
                    configure(device, entry.second)
                }

                override fun onDisconnected(device: CameraDevice) {
                    device.close()
                    failure()
                }

                override fun onError(device: CameraDevice, error: Int) {
                    device.close()
                    failure()
                }
            }, handler)
        } catch (_: Exception) {
            failure()
        }
    }

    private fun configure(device: CameraDevice, info: CameraCharacteristics) {
        val texture = preview.surfaceTexture ?: return failure()
        val config = info.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: return failure()
        val array = info.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE) ?: return failure()
        val idealRatio = array.width().toDouble() / array.height()
        val jpeg = config.getOutputSizes(ImageFormat.JPEG)
            ?.sortedWith(compareBy<Size> { if (it.width <= 2048 && it.height <= 2048) 0 else 1 }
                .thenBy { abs(it.width.toDouble() / it.height - idealRatio) }
                .thenBy { abs(it.width * it.height - 1920 * 1440) })
            ?.firstOrNull() ?: return failure()
        val viewSize = config.getOutputSizes(SurfaceTexture::class.java)
            ?.sortedWith(compareBy<Size> { if (it.width <= 1920 && it.height <= 1080) 0 else 1 }
                .thenBy { abs(it.width.toDouble() / it.height - jpeg.width.toDouble() / jpeg.height) }
                .thenBy { abs(it.width * it.height - 1280 * 960) })
            ?.firstOrNull()
            ?: return failure()
        previewSize = viewSize
        texture.setDefaultBufferSize(viewSize.width, viewSize.height)
        transformPreview(preview.width, preview.height)
        val target = Surface(texture)
        val output = ImageReader.newInstance(jpeg.width, jpeg.height, ImageFormat.JPEG, 2)
        previewSurface = target
        reader = output
        output.setOnImageAvailableListener({ source ->
            source.acquireNextImage()?.use { image ->
                try {
                    val data = image.planes[0].buffer
                    temporaryPhoto().also { file ->
                        file.outputStream().use { stream ->
                            val buffer = ByteArray(32 * 1024)
                            while (data.hasRemaining()) {
                                val count = minOf(buffer.size, data.remaining())
                                data.get(buffer, 0, count)
                                stream.write(buffer, 0, count)
                            }
                        }
                        photo = image.timestamp to file
                    }
                    completeIfReady()
                } catch (_: Exception) {
                    failure()
                }
            }
        }, handler)
        @Suppress("DEPRECATION")
        device.createCaptureSession(listOf(target, output.surface), object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(value: CameraCaptureSession) {
                if (!active) {
                    value.close()
                    return
                }
                session = value
                try {
                    val request = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                        .apply { addTarget(target) }
                    value.setRepeatingRequest(request.build(), null, handler)
                    captureButton.isEnabled = true
                } catch (_: Exception) {
                    failure()
                }
            }

            override fun onConfigureFailed(value: CameraCaptureSession) = failure()
        }, handler)
    }

    @Suppress("DEPRECATION")
    private fun transformPreview(width: Int, height: Int) {
        val buffer = previewSize ?: return
        if (width <= 0 || height <= 0) return
        val displayDegrees = windowManager.defaultDisplay.rotation * 90
        val sensorDegrees = characteristics?.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
        val rotation = ((sensorDegrees - displayDegrees) + 360) % 360
        val exchanged = rotation % 180 != 0
        val rotatedWidth = if (exchanged) buffer.height else buffer.width
        val rotatedHeight = if (exchanged) buffer.width else buffer.height
        val scale = minOf(width.toFloat() / rotatedWidth, height.toFloat() / rotatedHeight)
        val cx = width * 0.5f
        val cy = height * 0.5f
        preview.setTransform(Matrix().apply {
            setScale(scale * buffer.width / width, scale * buffer.height / height, cx, cy)
            postRotate(rotation.toFloat(), cx, cy)
        })
    }

    private fun takePhoto() {
        val device = camera ?: return
        val current = session ?: return
        val output = reader ?: return
        val info = characteristics ?: return
        captureButton.isEnabled = false
        heightSlider.isEnabled = false
        val cameraHeightM = (heightSlider.progress + 1) * 0.5
        val orientation = angle
        val jpegOrientation = ((info.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0) +
            (orientation ?: 0)) % 360
        try {
            val request = device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                addTarget(output.surface)
                set(CaptureRequest.JPEG_ORIENTATION, jpegOrientation)
                set(CaptureRequest.CONTROL_ENABLE_ZSL, false)
            }
            current.capture(request.build(), object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(value: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult) {
                    val timestamp = result.get(CaptureResult.SENSOR_TIMESTAMP) ?: return
                    captured = timestamp to orientation?.let {
                        pose(info, result, output, timestamp, jpegOrientation, it)?.apply {
                            putDouble("camera_height_m", cameraHeightM)
                        }
                    }
                    completeIfReady()
                }

                override fun onCaptureFailed(value: CameraCaptureSession, request: CaptureRequest, failure: CaptureFailure) {
                    this@FishingCameraActivity.failure()
                }
            }, handler)
            handler.postDelayed(timeout, 5000)
        } catch (_: Exception) {
            failure()
        }
    }

    private fun pose(
        info: CameraCharacteristics,
        result: TotalCaptureResult,
        output: ImageReader,
        timestamp: Long,
        jpegOrientation: Int,
        deviceAngle: Int,
    ): Bundle? {
        if (info.get(CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE) !=
            CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE_REALTIME
        ) return null
        val attitude = attitudes.minByOrNull { abs(it.timestamp - timestamp) } ?: return null
        if (abs(attitude.timestamp - timestamp) > 100_000_000L) return null
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            return null
        }
        val location = locations.asSequence()
            .filter { timestamp - it.elapsedRealtimeNanos in 0L..2_000_000_000L }
            .maxByOrNull { it.elapsedRealtimeNanos } ?: return null
        val array = info.get(CameraCharacteristics.SENSOR_INFO_PRE_CORRECTION_ACTIVE_ARRAY_SIZE) ?: return null
        val crop = result.get(CaptureResult.SCALER_CROP_REGION) ?: return null
        if (crop != info.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)) return null
        if (abs(output.width.toDouble() / output.height -
                array.width().toDouble() / array.height()) > 0.005
        ) return null
        val optics = intrinsics(info, result) ?: return null
        var (fx, fy, cx, cy) = optics
        repeat(jpegOrientation / 90) {
            val previousFocal = fx
            fx = fy
            fy = previousFocal
            val previousCenter = cx
            cx = 1 - cy
            cy = previousCenter
        }
        val exposureTime = System.currentTimeMillis() +
            (timestamp - SystemClock.elapsedRealtimeNanos()) / 1_000_000
        val declination = GeomagneticField(
            location.latitude.toFloat(),
            location.longitude.toFloat(),
            location.altitude.toFloat(),
            exposureTime,
        ).declination.toDouble() * PI / 180
        val matrix = attitude.deviceToWorld
        fun vector(x: Double, y: Double, z: Double): DoubleArray {
            val east = matrix[0] * x + matrix[1] * y + matrix[2] * z
            val north = matrix[3] * x + matrix[4] * y + matrix[5] * z
            return doubleArrayOf(
                east * cos(declination) + north * sin(declination),
                north * cos(declination) - east * sin(declination),
                matrix[6] * x + matrix[7] * y + matrix[8] * z,
            )
        }
        val angle = deviceAngle * PI / 180
        return Bundle().apply {
            putLong("exposure_ms", exposureTime)
            putDouble("latitude", location.latitude)
            putDouble("longitude", location.longitude)
            putDouble("position_error_m", location.accuracy.toDouble())
            putDouble("attitude_error_rad", attitude.errorRadians)
            putDoubleArray("right", vector(cos(angle), sin(angle), 0.0))
            putDoubleArray("up", vector(-sin(angle), cos(angle), 0.0))
            putDoubleArray("forward", vector(0.0, 0.0, -1.0))
            putDouble("focal_x", fx)
            putDouble("focal_y", fy)
            putDouble("center_x", cx)
            putDouble("center_y", cy)
        }
    }

    private fun intrinsics(info: CameraCharacteristics, result: TotalCaptureResult): DoubleArray? {
        val active = info.get(CameraCharacteristics.SENSOR_INFO_PRE_CORRECTION_ACTIVE_ARRAY_SIZE) ?: return null
        val calibration = result.get(CaptureResult.LENS_INTRINSIC_CALIBRATION)
            ?: info.get(CameraCharacteristics.LENS_INTRINSIC_CALIBRATION)
        if (calibration != null) {
            if (calibration.size < 5 || calibration[4] != 0f) return null
            return doubleArrayOf(
                calibration[0].toDouble() / active.width(),
                calibration[1].toDouble() / active.height(),
                calibration[2].toDouble() / active.width(),
                calibration[3].toDouble() / active.height(),
            )
        }
        // A full-sensor shot also has an estimated field of view from the
        // actual focal length and the known sensor dimensions.
        val focalLength = result.get(CaptureResult.LENS_FOCAL_LENGTH)?.toDouble() ?: return null
        val sensor = info.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE) ?: return null
        val pixels = info.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE) ?: return null
        if (focalLength <= 0 || sensor.width <= 0 || sensor.height <= 0) return null
        return doubleArrayOf(
            focalLength * pixels.width / sensor.width / active.width(),
            focalLength * pixels.height / sensor.height / active.height(),
            0.5, 0.5,
        )
    }

    private fun completeIfReady() {
        val (imageTimestamp, file) = photo ?: return
        val metadata = captured
        if (metadata == null && !timedOut) return
        handler.removeCallbacks(timeout)
        setResult(RESULT_OK, Intent().apply {
            putExtra("path", file.absolutePath)
            if (metadata?.first == imageTimestamp) putExtra("pose", metadata.second)
        })
        photo = null
        finish()
    }

    private fun temporaryPhoto(): File =
        File.createTempFile("fishing-camera-", ".jpg", cacheDir)

    private fun closeCamera() {
        handler.removeCallbacks(timeout)
        captureButton.isEnabled = false
        session?.close()
        session = null
        camera?.close()
        camera = null
        reader?.close()
        reader = null
        previewSurface?.release()
        previewSurface = null
        previewSize = null
        photo?.second?.delete()
        photo = null
        captured = null
    }

    private fun failure() {
        setResult(RESULT_FIRST_USER)
        finish()
    }

    private companion object {
        const val CAMERA_PERMISSION = 1
        const val LOCATION_PERMISSION = 2
    }
}

package app.convocapture

import android.Manifest.permission.POST_NOTIFICATIONS
import android.Manifest.permission.RECORD_AUDIO
import android.content.Intent
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Connects lib/core/audio/recorder.dart to the native recorder. */
class MainActivity : FlutterActivity() {
    private var sample: WavRecorder? = null
    private var asking: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "convocapture/recorder").setMethodCallHandler(::handle)
        EventChannel(messenger, "convocapture/recording").setStreamHandler(Ticker { status() })
        EventChannel(messenger, "convocapture/sample").setStreamHandler(Ticker { describe(sample, null) })
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "filesDir" -> result.success(filesDir.path)
            "askMicrophone" -> ask(result, RECORD_AUDIO, 1)
            "askNotifications" ->
                if (Build.VERSION.SDK_INT >= 33) ask(result, POST_NOTIFICATIONS, 2) else result.success("granted")
            "openSettings" -> {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
                result.success(null)
            }
            "keepScreenOn" -> {
                if (call.arguments == true) window.addFlags(FLAG_KEEP_SCREEN_ON) else window.clearFlags(FLAG_KEEP_SCREEN_ON)
                result.success(null)
            }
            "sampleStart" -> {
                if (!granted(RECORD_AUDIO)) return result.error("permission", null, null)
                sample?.stop()
                val next = WavRecorder(File(call.arguments as String))
                next.resume()
                if (next.recording) {
                    sample = next
                    result.success(null)
                } else {
                    next.stop()
                    result.error(next.reason ?: "failed", null, null)
                }
            }
            "sampleStop" -> {
                sample?.stop()
                sample = null
                result.success(null)
            }
            "start" -> start(call, result)
            "pause" -> {
                RecordingService.recorder?.pause()
                result.success(status())
            }
            "resume" -> {
                RecordingService.recorder?.resume()
                result.success(status())
            }
            "stop" -> {
                val ms = RecordingService.recorder?.stop()
                stopService(Intent(this, RecordingService::class.java))
                result.success(ms)
            }
            "status" -> result.success(status())
            else -> result.notImplemented()
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        if (!granted(RECORD_AUDIO)) return result.error("permission", null, null)
        if (RecordingService.recorder != null) return result.error("busy", null, null)
        RecordingService.started = { error -> if (error == null) result.success(null) else result.error(error, null, null) }
        try {
            startForegroundService(
                Intent(this, RecordingService::class.java)
                    .putExtra("id", call.argument<String>("id"))
                    .putExtra("path", call.argument<String>("path")),
            )
        } catch (e: RuntimeException) {
            RecordingService.started = null
            result.error("failed", null, null)
        }
    }

    private fun status() = describe(RecordingService.recorder, RecordingService.sessionId)

    private fun describe(r: WavRecorder?, id: String?): Map<String, Any?> = mapOf(
        "active" to (r != null),
        "recording" to (r?.recording == true),
        "ms" to (r?.durationMs ?: 0L),
        "level" to (r?.level ?: 0.0),
        "reason" to r?.reason,
        "id" to id,
    )

    private fun granted(permission: String) = checkSelfPermission(permission) == PERMISSION_GRANTED

    private fun ask(result: MethodChannel.Result, permission: String, code: Int) {
        if (granted(permission)) return result.success("granted")
        if (asking != null) return result.error("busy", null, null)
        asking = result
        requestPermissions(arrayOf(permission), code)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val permission = permissions.firstOrNull()
        val answer = when {
            grantResults.firstOrNull() == PERMISSION_GRANTED -> "granted"
            permission != null && !shouldShowRequestPermissionRationale(permission) -> "blocked"
            else -> "denied"
        }
        asking?.success(answer)
        asking = null
    }

    /** A voice sample must never keep listening once the app is out of sight. */
    override fun onStop() {
        sample?.stop()
        sample = null
        super.onStop()
    }

    /** Sends the current status ten times a second while someone is listening. */
    private class Ticker(private val read: () -> Any) : EventChannel.StreamHandler {
        private val main = Handler(Looper.getMainLooper())
        private var tick: Runnable? = null

        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            onCancel(null)
            tick = object : Runnable {
                override fun run() {
                    events.success(read())
                    main.postDelayed(this, 100)
                }
            }.also(main::post)
        }

        override fun onCancel(arguments: Any?) {
            tick?.let(main::removeCallbacks)
            tick = null
        }
    }
}

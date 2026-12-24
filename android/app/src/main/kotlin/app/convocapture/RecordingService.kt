package app.convocapture

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import java.io.File

/** Keeps a conversation recording while the screen is locked or the app is swiped away. */
class RecordingService : Service() {
    private lateinit var wakeLock: PowerManager.WakeLock

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "convocapture:recording")
        wakeLock.setReferenceCounted(false)
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Recording", NotificationManager.IMPORTANCE_LOW),
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getStringExtra("id")
        val path = intent?.getStringExtra("path")
        var error: String? = null
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                startForeground(NOTE, notification(true), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(NOTE, notification(true))
            }
            if (id == null || path == null) {
                error = "failed"
            } else {
                val next = WavRecorder(File(path)) { changed() }
                recorder = next
                sessionId = id
                next.resume()
                if (!next.recording) {
                    error = next.reason ?: "failed"
                    next.stop()
                }
            }
        } catch (e: Exception) {
            error = "failed"
        }
        if (error != null) close()
        started?.invoke(error)
        started = null
        return START_NOT_STICKY
    }

    private fun changed() {
        val on = recorder?.recording == true
        if (on) wakeLock.acquire(MAX_WAKE_MS) else wakeLock.release()
        getSystemService(NotificationManager::class.java).notify(NOTE, notification(on))
    }

    private fun notification(on: Boolean): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_recording)
            .setContentTitle(if (on) "Recording this conversation" else "Recording is paused")
            .setContentText(if (on) "Tap to open" else "Nothing is being recorded")
            .setColor(0xFFD70015.toInt())
            .setContentIntent(open)
            .setOngoing(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .apply { if (Build.VERSION.SDK_INT >= 31) setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE) }
            .build()
    }

    private fun close() {
        recorder = null
        sessionId = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        recorder?.stop()
        recorder = null
        sessionId = null
        if (wakeLock.isHeld) wakeLock.release()
        super.onDestroy()
    }

    /** One recording at a time, shared with the activity in the same process. Main thread only. */
    companion object {
        private const val CHANNEL = "recording"
        private const val NOTE = 1
        private const val MAX_WAKE_MS = 6 * 60 * 60 * 1000L

        var recorder: WavRecorder? = null
            private set
        var sessionId: String? = null
            private set
        var started: ((String?) -> Unit)? = null
    }
}

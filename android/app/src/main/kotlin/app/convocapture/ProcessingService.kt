package app.convocapture

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.PowerManager

/** Keeps the phone working while a transcript is written. The work itself is in Dart. */
class ProcessingService : Service() {
    private lateinit var wakeLock: PowerManager.WakeLock

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = this
        wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "convocapture:transcript")
        wakeLock.acquire(MAX_WAKE_MS)
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Writing transcripts", NotificationManager.IMPORTANCE_LOW),
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(NOTE, notification(percent), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        if (percent == null) stopSelf() // Finished before Android got here.
        return START_NOT_STICKY
    }

    private fun notification(percent: Int?): Notification = Notification.Builder(this, CHANNEL)
        .setSmallIcon(R.drawable.ic_recording)
        .setContentTitle("Writing your transcript")
        .setProgress(100, percent ?: 0, percent == 0)
        .setOngoing(true)
        .setContentIntent(
            PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE),
        )
        .build()

    /** Android 15 limits this kind of work to six hours a day. Finished lines are already saved. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    override fun onDestroy() {
        running = null
        if (wakeLock.isHeld) wakeLock.release()
        super.onDestroy()
    }

    /** Main thread only. */
    companion object {
        private const val CHANNEL = "transcript"
        private const val NOTE = 2
        private const val MAX_WAKE_MS = 6 * 60 * 60 * 1000L
        private var running: ProcessingService? = null
        private var percent: Int? = null

        /** Shows progress, or stops when [value] is null. */
        fun show(context: Context, value: Int?) {
            val starting = percent == null && value != null
            percent = value
            val service = running
            when {
                value == null -> service?.stopSelf()
                service != null -> service.getSystemService(NotificationManager::class.java)
                    .notify(NOTE, service.notification(value))
                starting -> try {
                    context.startForegroundService(Intent(context, ProcessingService::class.java))
                } catch (_: IllegalStateException) {
                    // The app is in the background. Work continues for as long as Android allows.
                }
            }
        }
    }
}

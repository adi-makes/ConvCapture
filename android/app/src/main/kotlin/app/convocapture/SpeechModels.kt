package app.convocapture

import android.content.Context
import android.os.Handler
import android.os.Looper
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import kotlin.concurrent.thread

/**
 * The speech engine needs real files, so the models packed in the app are unpacked once.
 * Reports a folder, or "storage" or "models" when that is impossible.
 */
object SpeechModels {
    private const val PACKED = "speech"
    private const val NEEDED_BYTES = 1000L * 1024 * 1024

    fun unpack(context: Context, done: (String?, String?) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        thread(name = "speech-models") {
            var error: String? = null
            val dir = File(context.filesDir, "models")
            try {
                copy(context, dir)
            } catch (_: FileNotFoundException) {
                error = "models"
            } catch (_: IOException) {
                error = "storage"
            }
            main.post { if (error == null) done(dir.path, null) else done(null, error) }
        }
    }

    private fun copy(context: Context, dir: File) {
        val marker = File(dir, "version.txt")
        val version = try {
            context.assets.open("$PACKED/version.txt").use { it.reader().readText() }
        } catch (e: FileNotFoundException) {
            if (marker.exists()) return // A debug build with models pushed by tool/push_models.mjs.
            throw e
        }
        if (marker.exists() && marker.readText() == version) return
        dir.deleteRecursively()
        dir.mkdirs()
        if (dir.usableSpace < NEEDED_BYTES) throw IOException("storage")
        for (name in context.assets.list(PACKED).orEmpty()) {
            if (name == marker.name) continue
            context.assets.open("$PACKED/$name").use { from ->
                File(dir, name).outputStream().use { from.copyTo(it, 1 shl 20) }
            }
        }
        marker.writeText(version) // Last, so a half-finished copy starts again.
    }
}

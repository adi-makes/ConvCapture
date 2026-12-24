package app.convocapture

import android.media.MediaPlayer
import java.io.IOException

/** Plays one recording. Main thread only. */
object Player {
    private var player: MediaPlayer? = null
    private var path: String? = null

    fun play(file: String, ms: Int): Boolean {
        if (!seek(file, ms)) return false
        player?.start()
        return true
    }

    /** Moves without starting to play. */
    fun seek(file: String, ms: Int): Boolean {
        try {
            if (path != file) {
                close()
                player = MediaPlayer().apply {
                    setDataSource(file)
                    prepare()
                }
                path = file
            }
            player?.seekTo(ms.toLong(), MediaPlayer.SEEK_CLOSEST)
            return true
        } catch (_: IOException) {
            close()
        } catch (_: IllegalStateException) {
            close()
        }
        return false
    }

    fun pause() {
        player?.let { if (it.isPlaying) it.pause() }
    }

    fun close() {
        player?.release()
        player = null
        path = null
    }

    fun status(): Map<String, Any> = mapOf(
        "playing" to (player?.isPlaying == true),
        "ms" to (player?.currentPosition ?: 0),
    )
}

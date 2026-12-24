package app.convocapture

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/**
 * Records 16 kHz mono PCM into a WAV file. Audio reaches the file every 100 ms and the header is
 * refreshed every few seconds, so a killed app leaves a file that can be repaired.
 *
 * Pausing releases the microphone completely. Call all methods from the main thread.
 */
class WavRecorder(private val file: File, private val onChange: () -> Unit = {}) {
    @Volatile var recording = false
        private set

    /** Why recording paused by itself: "interrupted", "storage" or "failed". Null if the user paused. */
    @Volatile var reason: String? = null
        private set

    @Volatile var level = 0.0
        private set

    @Volatile private var dataBytes = 0L
    val durationMs get() = dataBytes / BYTES_PER_MS

    private val out = RandomAccessFile(file, "rw")
    private val main = Handler(Looper.getMainLooper())
    private var worker: Worker? = null
    private var closed = false

    init {
        out.setLength(0)
        out.write(ByteArray(HEADER))
        writeHeader()
    }

    fun resume() {
        if (recording || closed) return
        if (lowOnStorage()) return paused("storage")
        val next = Worker()
        if (!next.open()) return paused("failed")
        reason = null
        recording = true
        worker = next
        next.start()
        onChange()
    }

    fun pause() {
        if (!recording) return
        finishWorker()
        paused(null)
    }

    /** Finishes the file and returns its length in milliseconds. */
    fun stop(): Long {
        if (closed) return durationMs
        finishWorker()
        recording = false
        level = 0.0
        closed = true
        writeHeader()
        out.close()
        return durationMs
    }

    private fun paused(why: String?) {
        recording = false
        level = 0.0
        reason = why
        onChange()
    }

    private fun finishWorker() {
        worker?.let {
            it.running = false
            it.join(2000)
        }
        worker = null
    }

    private fun lowOnStorage() = (file.parentFile?.usableSpace ?: 0) < MIN_FREE_BYTES

    private fun writeHeader() {
        val h = ByteBuffer.allocate(HEADER).order(ByteOrder.LITTLE_ENDIAN)
        h.put("RIFF".toByteArray()).putInt((36 + dataBytes).toInt()).put("WAVEfmt ".toByteArray())
        h.putInt(16).putShort(1).putShort(1).putInt(RATE).putInt(RATE * 2).putShort(2).putShort(16)
        h.put("data".toByteArray()).putInt(dataBytes.toInt())
        out.seek(0)
        out.write(h.array())
        out.seek(HEADER + dataBytes)
        out.fd.sync()
    }

    private inner class Worker : Thread("wav-recorder") {
        @Volatile var running = true
        private lateinit var mic: AudioRecord

        @SuppressLint("MissingPermission") // The activity checks it before every start.
        fun open(): Boolean = try {
            val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            mic = AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE,
                AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(min, RATE * 2),
            )
            if (mic.state == AudioRecord.STATE_INITIALIZED) {
                mic.startRecording()
                val started = mic.recordingState == AudioRecord.RECORDSTATE_RECORDING
                if (!started) mic.release()
                started
            } else {
                mic.release()
                false
            }
        } catch (_: RuntimeException) {
            false
        }

        override fun run() {
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_AUDIO)
            val samples = ShortArray(RATE / 10)
            val bytes = ByteBuffer.allocate(samples.size * 2).order(ByteOrder.LITTLE_ENDIAN)
            var chunk = 0
            var problem: String? = null
            try {
                while (running && problem == null) {
                    val n = mic.read(samples, 0, samples.size)
                    if (n <= 0) {
                        problem = "failed"
                        break
                    }
                    bytes.clear()
                    var sum = 0.0
                    for (i in 0 until n) {
                        bytes.putShort(samples[i])
                        val v = samples[i] / 32768.0
                        sum += v * v
                    }
                    out.write(bytes.array(), 0, n * 2)
                    dataBytes += n * 2
                    level = sqrt(sum / n)
                    chunk++
                    if (chunk % 5 == 0 && mic.activeRecordingConfiguration?.isClientSilenced == true) problem = "interrupted"
                    if (chunk % 50 == 0) {
                        writeHeader()
                        if (lowOnStorage()) problem = "storage"
                    }
                }
                writeHeader()
            } catch (_: java.io.IOException) {
                problem = "storage"
            } finally {
                mic.release()
            }
            // Only report if nobody has paused or resumed since.
            if (problem != null) main.post { if (worker === this) { worker = null; paused(problem) } }
        }
    }

    private companion object {
        const val RATE = 16000
        const val BYTES_PER_MS = 32
        const val HEADER = 44
        const val MIN_FREE_BYTES = 100L * 1024 * 1024
    }
}

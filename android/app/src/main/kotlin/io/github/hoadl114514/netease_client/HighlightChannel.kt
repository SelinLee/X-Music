package io.github.hoadl114514.netease_client

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.FileInputStream
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

// 独立解码完整缓存文件，不占用播放器的音频输出链路。
object HighlightChannel {
    private val worker = Executors.newSingleThreadExecutor()
    private val generation = AtomicInteger()
    private val main = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "x_music/highlights").setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> {
                    generation.incrementAndGet()
                    result.success(null)
                }
                "energy" -> {
                    val id = generation.incrementAndGet()
                    val path = call.arguments as String
                    worker.execute {
                        Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
                        val values = runCatching { decode(path, id) }.getOrNull()
                        main.post { result.success(values) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun decode(path: String, id: Int): List<Double>? {
        if (id != generation.get()) return null
        val extractor = MediaExtractor()
        try {
            FileInputStream(path).use { extractor.setDataSource(it.fd) }
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return null
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            try {
                codec.configure(format, null, null, 0)
                codec.start()
                return measure(extractor, codec, id)
            } finally {
                codec.release()
            }
        } finally {
            extractor.release()
        }
    }

    private fun measure(src: MediaExtractor, codec: MediaCodec, id: Int): List<Double>? {
        val info = MediaCodec.BufferInfo()
        val power = mutableListOf<Double>()
        var eof = false
        var samplesPerSecond = 0
        var count = 0
        var sum = 0.0
        val deadline = SystemClock.elapsedRealtime() + 60000
        while (generation.get() == id && SystemClock.elapsedRealtime() < deadline && power.size <= 1200) {
            if (!eof) {
                val input = codec.dequeueInputBuffer(2000)
                if (input >= 0) {
                    val size = src.readSampleData(codec.getInputBuffer(input)!!, 0)
                    if (size < 0) {
                        codec.queueInputBuffer(input, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        eof = true
                    } else {
                        codec.queueInputBuffer(input, 0, size, src.sampleTime, 0)
                        src.advance()
                    }
                }
            }
            val index = codec.dequeueOutputBuffer(info, 2000)
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val output = codec.outputFormat
                if (output.containsKey("pcm-encoding") &&
                    output.getInteger("pcm-encoding") != AudioFormat.ENCODING_PCM_16BIT) return null
                samplesPerSecond = output.getInteger(MediaFormat.KEY_SAMPLE_RATE) *
                    output.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            }
            if (index < 0) continue
            if (info.size > 0) {
                if (samplesPerSecond <= 0) return null
                val pcm = codec.getOutputBuffer(index)!!.order(ByteOrder.nativeOrder()).asShortBuffer()
                while (pcm.hasRemaining()) {
                    val x = pcm.get() / 32768.0
                    sum += x * x
                    if (++count == samplesPerSecond) {
                        power.add(sum / count)
                        count = 0
                        sum = 0.0
                    }
                }
            }
            codec.releaseOutputBuffer(index, false)
            if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return power
        }
        return null
    }
}

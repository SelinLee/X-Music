package io.github.hoadl114514.netease_client

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sqrt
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
                "spectrum" -> {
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

    private fun decode(path: String, id: Int): FloatArray? {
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

    private fun measure(src: MediaExtractor, codec: MediaCodec, id: Int): FloatArray? {
        val info = MediaCodec.BufferInfo()
        var spectrum: Spectrum? = null
        var eof = false
        val deadline = SystemClock.elapsedRealtime() + 60000
        while (generation.get() == id && SystemClock.elapsedRealtime() < deadline) {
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
                val rate = output.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                val channels = output.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                val current = spectrum
                if (current == null) {
                    spectrum = Spectrum(rate, channels)
                } else if (rate != current.rate || channels != current.channels) return null
            }
            if (index < 0) continue
            if (info.size > 0) {
                val target = spectrum ?: return null
                val pcm = codec.getOutputBuffer(index)!!.order(ByteOrder.nativeOrder()).asShortBuffer()
                while (pcm.hasRemaining()) target.add(pcm.get())
            }
            codec.releaseOutputBuffer(index, false)
            if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return spectrum?.result()
        }
        return null
    }
}

// 与 iOS 共用帧格式：每 250 ms 取能量最大的声道，避免反相信号抵消。
// 对帧中央 2048 点做 Hann 加窗，用 Goertzel 直接测量 60 个半音频率。
private class Spectrum(val rate: Int, val channels: Int) {
    init {
        require(rate in 12000..384000 && channels in 1..8)
    }

    private val step = rate / 12000
    private val length = (rate + 3) / 4
    private val samples = ShortArray(length * channels)
    private val power = DoubleArray(channels)
    private val window = DoubleArray(2048) { 0.5 - 0.5 * cos(2 * PI * it / 2047) }
    private val signal = DoubleArray(2048)
    private val coefficients = DoubleArray(60) {
        2 * cos(2 * PI * 440 * 2.0.pow((it - 21) / 12.0) * step / rate)
    }
    private var output = FloatArray(61 * 1024)
    private var frames = 0
    private var used = 0
    private fun frameSize() = ((frames + 1) * rate / 4 - frames * rate / 4) * channels

    fun add(value: Short) {
        val x = value / 32768.0
        power[used % channels] += x * x
        samples[used++] = value
        if (used < frameSize()) return
        require(frames < 4800)
        val offset = frames * 61
        if (offset == output.size) output = output.copyOf(output.size * 2)
        output[offset] = (power.sum() / used).toFloat()
        val channel = power.indices.maxByOrNull { power[it] } ?: 0
        var pos = (used / channels - step * 2048) / 2 * channels + channel
        for (i in signal.indices) {
            var sum = 0
            repeat(step) {
                sum += samples[pos].toInt()
                pos += channels
            }
            signal[i] = window[i] * sum / (32768.0 * step)
        }
        for (k in coefficients.indices) {
            val coefficient = coefficients[k]
            var a = 0.0
            var b = 0.0
            for (v in signal) {
                val next = v + coefficient * a - b
                b = a
                a = next
            }
            val magnitude = sqrt(maxOf(0.0, a * a + b * b - coefficient * a * b))
            output[offset + k + 1] = (magnitude / 1024).toFloat()
        }
        frames++
        used = 0
        power.fill(0.0)
    }

    fun result() = output.copyOf(frames * 61)
}

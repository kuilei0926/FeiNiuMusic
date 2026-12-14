package com.feiniu.music

import android.media.audiofx.Visualizer
import io.flutter.plugin.common.EventChannel
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.sqrt

class PlaybackSpectrum : EventChannel.StreamHandler {
    private var analyzer: Visualizer? = null

    private fun stop() {
        val current = analyzer ?: return
        analyzer = null
        try {
            current.enabled = false
        } catch (_: RuntimeException) {
        }
        current.release()
    }

    override fun onCancel(arguments: Any?) = stop()

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        val session = (arguments as? Number)?.toInt() ?: 0
        if (session < 0) {
            events.endOfStream()
            return
        }
        try {
            val source = Visualizer(session)
            analyzer = source
            check(source.setCaptureSize(Visualizer.getCaptureSizeRange().last()) == Visualizer.SUCCESS)
            val listener = object : Visualizer.OnDataCaptureListener {
                private val bands = DoubleArray(32)

                override fun onWaveFormDataCapture(sender: Visualizer, data: ByteArray, rate: Int) = Unit

                override fun onFftDataCapture(sender: Visualizer, data: ByteArray, rate: Int) {
                    if (sender !== analyzer || data.size < 4) return
                    val limit = data.size / 2
                    var start = 1
                    for (index in bands.indices) {
                        val end = limit.toDouble().pow((index + 1.0) / bands.size)
                            .toInt().coerceIn(start, limit)
                        var peak = 0
                        for (bin in start until maxOf(start + 1, end)) {
                            val real = data[2 * bin].toInt()
                            val imaginary = data[2 * bin + 1].toInt()
                            peak = maxOf(peak, real * real + imaginary * imaginary)
                        }
                        val level = (ln(1 + sqrt(peak.toDouble())) / ln(182.0)).coerceIn(0.0, 1.0)
                        bands[index] = maxOf(level, bands[index] * 0.81)
                        start = end.coerceAtMost(limit - 1)
                    }
                    events.success(bands.toList())
                }
            }
            check(source.setDataCaptureListener(
                listener,
                minOf(Visualizer.getMaxCaptureRate(), 24000),
                false,
                true
            ) == Visualizer.SUCCESS)
            check(source.setEnabled(true) == Visualizer.SUCCESS)
        } catch (error: RuntimeException) {
            stop()
            events.error("spectrum_unavailable", error.message, null)
            events.endOfStream()
        }
    }
}

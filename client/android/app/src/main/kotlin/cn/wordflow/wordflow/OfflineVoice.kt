package cn.wordflow.wordflow

import android.media.AudioTrack
import android.media.AudioFormat
import android.media.AudioAttributes
import android.util.AtomicFile
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.Locale

// 只在本机存一份个人语音包。索引使用文本摘要，不向同步服务发送音频。
class OfflineVoice(private val file: File) {
    private val storage = AtomicFile(file)
    private var clips: Map<ByteBuffer, Pair<Int,Int>>? = null
    private var track: AudioTrack? = null

    private fun parse(bytes: ByteArray): Map<ByteBuffer, Pair<Int,Int>> {
        require(bytes.size in 4500..48000032)
        val end = bytes.size - 32
        val sha = MessageDigest.getInstance("SHA-256")
        sha.update(bytes, 0, end)
        require(sha.digest().contentEquals(bytes.copyOfRange(end,bytes.size)))
        val buf = ByteBuffer.wrap(bytes,0,end).order(ByteOrder.LITTLE_ENDIAN)
        require(ByteArray(8).also { buf.get(it) }.decodeToString() == "WFPCM001")
        val index = mutableMapOf<ByteBuffer, Pair<Int,Int>>()
        while (buf.hasRemaining()) {
            val key = ByteBuffer.wrap(ByteArray(32).also { buf.get(it) })
            val size = buf.int
            require(size in 4410..1323000 && size % 2 == 0 && size <= buf.remaining())
            require(index.put(key,buf.position() to size) == null)
            buf.position(buf.position()+size)
        }
        return index
    }

    // 校验和与全部边界通过后才替换旧包，错误文件不影响原来的发音。
    @Synchronized fun install(bytes: ByteArray): Int {
        val index = parse(bytes)
        val stream = storage.startWrite()
        try {
            stream.write(bytes)
            storage.finishWrite(stream)
        } catch(e: Exception) {
            storage.failWrite(stream)
            throw e
        }
        clips = index
        return index.size
    }

    @Synchronized fun load() {
        if (clips == null && file.exists()) clips = runCatching { parse(storage.readFully()) }.getOrNull()
    }

    @Synchronized fun clear() {
        clips = null
        storage.delete()
    }

    fun stop() {
        track?.release()
        track = null
    }

    @Synchronized fun play(text: String, rate: Double): Boolean {
        val key = MessageDigest.getInstance("SHA-256").digest(text.trim().lowercase(Locale.ROOT).toByteArray())
        val (offset,size) = clips?.get(ByteBuffer.wrap(key)) ?: return false
        return runCatching {
            val pcm = ByteArray(size)
            RandomAccessFile(file,"r").use { it.seek(offset.toLong()); it.readFully(pcm) }
            val audio = AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(22050).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(size).build()
            track = audio
            check(audio.write(pcm,0,size) == size)
            audio.play()
            if (rate != 1.0) runCatching { audio.playbackParams = audio.playbackParams.setSpeed(rate.toFloat()) }
            true
        }.getOrElse { stop(); false }
    }
}

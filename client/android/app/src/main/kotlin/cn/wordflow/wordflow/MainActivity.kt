package cn.wordflow.wordflow

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Build
import android.net.Network
import android.net.ConnectivityManager
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.security.KeyStore
import java.util.Locale
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private var device: MethodChannel? = null
    private val network = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            runOnUiThread { device?.invokeMethod("networkReady", null) }
        }
    }
    private var watching = false
    private var speech: TextToSpeech? = null
    private var speechReady = false
    private var pending: MethodChannel.Result? = null
    private var importingVoice = false
    private val offline by lazy { OfflineVoice(java.io.File(filesDir, "personal.wfvoice")) }
    private var writing: ByteArray? = null
    private val io = Executors.newSingleThreadExecutor()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            watching = runCatching {
                getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(network)
            }.isSuccess
        }
        speech = TextToSpeech(this) { code -> speechReady = code == TextToSpeech.SUCCESS }
        io.execute { offline.load() }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        device = MethodChannel(engine.dartExecutor.binaryMessenger, "cn.wordflow/device")
        device?.setMethodCallHandler { call, reply ->
            try {
                when (call.method) {
                    "home" -> reply.success(filesDir.absolutePath)
                    "say" -> {
                        val text = call.argument<String>("text")!!
                        val rate = call.argument<Double>("rate")!!
                        offline.stop()
                        speech?.stop()
                        val locale = Locale.forLanguageTag(call.argument<String>("voice")!!)
                        if (locale == Locale.US && offline.play(text,rate)) {
                            reply.success(true)
                            return@setMethodCallHandler
                        }
                        val tts = speech
                        // 只使用明确支持本地播放的引擎声音，缺包时让用户继续学习。
                        val voice = if (speechReady) tts?.voices?.firstOrNull {
                            it.locale.language == locale.language && it.locale.country == locale.country &&
                            !it.isNetworkConnectionRequired && !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
                        } else null
                        if (tts == null || voice == null || tts.setVoice(voice) != TextToSpeech.SUCCESS) {
                            reply.success(offline.play(text,rate))
                        } else {
                            tts.setSpeechRate(call.argument<Double>("rate")!!.toFloat())
                            reply.success(tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "wf") == TextToSpeech.SUCCESS || offline.play(text,rate))
                        }
                    }
                    "stop" -> { offline.stop(); speech?.stop(); reply.success(null) }
                    "clearVoice" -> { offline.stop(); offline.clear(); reply.success(null) }
                    "seal", "unseal" -> reply.success(crypt(call.arguments as ByteArray, call.method == "seal"))
                    "open", "save", "installVoice" -> {
                        if (pending != null) { reply.error("busy", "请先完成文件操作", null); return@setMethodCallHandler }
                        val save = call.method == "save"
                        importingVoice = call.method == "installVoice"
                        val select = Intent(if (save) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                        select.addCategory(Intent.CATEGORY_OPENABLE)
                        select.type = if (save) "application/octet-stream" else "*/*"
                        if (save) select.putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                        writing = if (save) call.argument<ByteArray>("bytes") else null
                        pending = reply
                        try { startActivityForResult(select, 7421) } catch (e: Exception) { pending = null; writing = null; throw e }
                    }
                    else -> reply.notImplemented()
                }
            } catch (e: Exception) { reply.error("device", e.localizedMessage, null) }
        }
    }

    // 密钥不可导出。数据库只收到随机 IV + 认证密文，不保存密码。
    private fun crypt(input: ByteArray, encrypt: Boolean): ByteArray {
        val alias = "wordflow.access.v1"
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!ks.containsAlias(alias)) {
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            generator.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            generator.generateKey()
        }
        val key = ks.getKey(alias, null) as SecretKey
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (encrypt) {
            cipher.init(Cipher.ENCRYPT_MODE, key)
            return cipher.iv + cipher.doFinal(input)
        }
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, input.copyOfRange(0, 12)))
        return cipher.doFinal(input, 12, input.size - 12)
    }

    @Deprecated("FlutterActivity forwards document selection results here")
    override fun onActivityResult(request: Int, result: Int, data: Intent?) {
        super.onActivityResult(request, result, data)
        if (request != 7421) return
        val reply = pending ?: return
        val output = writing
        val voice = importingVoice
        pending = null
        writing = null
        val uri = data?.data
        if (result != Activity.RESULT_OK || uri == null) { reply.success(null); return }
        io.execute {
            try {
                if (output != null) {
                    requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { it.write(output) }
                    runOnUiThread { reply.success(true) }
                } else {
                    val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                        if (it.moveToFirst()) it.getString(0) else null
                    } ?: "words.txt"
                    val buffer = ByteArrayOutputStream()
                    requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                        val chunk = ByteArray(16384)
                        while (true) {
                            val n = input.read(chunk)
                            if (n <= 0) break
                            require(buffer.size() + n <= 64 * 1024 * 1024) { "文件超过 64 MiB" }
                            buffer.write(chunk, 0, n)
                        }
                    }
                    val payload: Any = if (voice) offline.install(buffer.toByteArray())
                        else mapOf("name" to name, "bytes" to buffer.toByteArray())
                    runOnUiThread { reply.success(payload) }
                }
            } catch (e: Exception) { runOnUiThread { reply.error("file", if (voice) "无法读取语音包，请选择完整的 .wfvoice 文件" else e.localizedMessage, null) } }
        }
    }
    override fun onDestroy() {
        if (watching) {
            runCatching { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(network) }
        }
        device = null
        offline.stop()
        speech?.stop()
        speech?.shutdown()
        io.shutdown()
        super.onDestroy()
    }
}

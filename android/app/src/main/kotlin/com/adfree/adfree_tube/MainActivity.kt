package com.adfree.adfree_tube

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity giữ Flutter engine sống khi app chạy nền (phát nhạc nền).
class MainActivity : AudioServiceActivity() {
    private lateinit var channel: MethodChannel
    private var pending: MethodChannel.Result? = null
    private var recognizer: SpeechRecognizer? = null
    private val voiceRequest = 4711
    private val micPermission = 4712

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mrt/update").setMethodCallHandler { call, result ->
            if (call.method == "install") result.success(installApk(call.argument<String>("path")!!))
            else result.notImplemented()
        }
        val focus = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mrt/focus")
        AudioFocus.onCall = { focus.invokeMethod("call", it) }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mrt/voice")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "listen" -> {
                    reply(null)
                    pending = result
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                        startListening()
                    } else {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), micPermission)
                    }
                }
                "cancel" -> {
                    recognizer?.cancel()
                    reply(null)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Mở trình cài đặt của Android cho tệp APK bản mới.
    private fun installApk(path: String): String {
        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            return try {
                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                "permission"
            } catch (e: ActivityNotFoundException) {
                "nosettings"
            }
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path))
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            startActivity(intent)
            "ok"
        } catch (e: ActivityNotFoundException) {
            "nosettings"
        }
    }

    private fun reply(text: String?) {
        val p = pending ?: return
        pending = null
        p.success(text)
    }

    private fun recognizerIntent() = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
        putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        putExtra(RecognizerIntent.EXTRA_PROMPT, "Nói tên bài hát hoặc ca sĩ")
        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
        // Cho nghỉ giữa câu lâu hơn một chút, không bị cắt ngang khi ngập ngừng.
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500L)
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 2000L)
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS, 1500L)
    }

    /// Chọn câu chắc chắn nhất trong các câu nhận được (bỏ câu rỗng / chỉ là tiếng ồn).
    private fun best(b: Bundle?): String? {
        val list = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) ?: return null
        val conf = b.getFloatArray(SpeechRecognizer.CONFIDENCE_SCORES)
        return list.indices
            .filter { list[it].trim().length >= 2 }
            .maxByOrNull { if (conf != null && it < conf.size && conf[it] >= 0f) conf[it] - it * 0.01f else -it.toFloat() }
            ?.let { list[it] }
    }

    /// Nhận giọng nói ngay trong app (không mở màn hình khác) → kết quả luôn quay về đúng chỗ.
    private fun startListening() {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            // Không có dịch vụ nhận dạng trong app → thử hộp thoại của Google.
            try {
                startActivityForResult(recognizerIntent(), voiceRequest)
            } catch (e: ActivityNotFoundException) {
                pending?.error("unavailable", "Thiết bị không có nhận dạng giọng nói", null)
                pending = null
            }
            return
        }
        recognizer?.destroy()
        recognizer = SpeechRecognizer.createSpeechRecognizer(this).apply {
            setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) { channel.invokeMethod("ready", null) }
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) { channel.invokeMethod("level", rmsdB.toDouble()) }
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onError(error: Int) { reply(null) }
                override fun onResults(results: Bundle?) {
                    reply(best(results))
                }
                override fun onPartialResults(partial: Bundle?) {
                    val t = partial?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                    if (!t.isNullOrBlank()) channel.invokeMethod("partial", t)
                }
                override fun onEvent(eventType: Int, params: Bundle?) {}
            })
            startListening(recognizerIntent())
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != micPermission) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            startListening()
        } else {
            pending?.error("denied", "Chưa cho phép dùng micro", null)
            pending = null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != voiceRequest) return
        reply(if (resultCode == RESULT_OK) data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null)
    }

    override fun onDestroy() {
        recognizer?.destroy()
        recognizer = null
        super.onDestroy()
    }
}

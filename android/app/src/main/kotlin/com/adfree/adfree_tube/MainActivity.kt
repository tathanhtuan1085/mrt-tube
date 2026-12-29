package com.adfree.adfree_tube

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.app.SearchManager
import android.app.UiModeManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import android.media.MediaCodecList
import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.view.View
import android.speech.RecognitionListener
import android.speech.RecognitionService
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity giữ Flutter engine sống khi app chạy nền (phát nhạc nền).
class MainActivity : AudioServiceActivity() {
    private lateinit var channel: MethodChannel
    private lateinit var focus: MethodChannel
    private var pending: MethodChannel.Result? = null
    private var recognizer: SpeechRecognizer? = null
    private var recognizerFailed = false
    private val voiceRequest = 4711
    private val micPermission = 4712
    private val micKeys = setOf(KeyEvent.KEYCODE_SEARCH, KeyEvent.KEYCODE_ASSIST, KeyEvent.KEYCODE_VOICE_ASSIST)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mrt/update").setMethodCallHandler { call, result ->
            if (call.method == "install") result.success(installApk(call.argument<String>("path")!!))
            else result.notImplemented()
        }
        focus = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mrt/focus")
        AudioFocus.onCall = { focus.invokeMethod("call", it) }
        AudioFocus.onLog = { focus.invokeMethod("log", it) }
        focus.setMethodCallHandler { call, result ->
            when (call.method) {
                "screenOn" -> result.success(getSystemService(PowerManager::class.java).isInteractive)
                "tv" -> result.success(mapOf("tv" to isTv, "noCodec" to if (isTv) noHardwareCodec() else emptyList(),
                    "query" to searchQuery(intent)))
                else -> result.notImplemented()
            }
        }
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
                "stop" -> { // ngừng thu âm, chờ câu chốt ở onResults
                    recognizer?.stopListening()
                    result.success(null)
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

    /// Thử giao diện TV trên máy khác: adb shell setprop log.tag.MRT_TV DEBUG
    private val isTv by lazy {
        packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            getSystemService(UiModeManager::class.java).currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            Log.isLoggable("MRT_TV", Log.DEBUG)
    }

    /// Chuẩn hình mà máy không có bộ giải mã phần cứng (tên như trong trang YouTube).
    private fun noHardwareCodec(): List<String> = try {
        val hw = MediaCodecList(MediaCodecList.ALL_CODECS).codecInfos.filter { c ->
            !c.isEncoder && if (Build.VERSION.SDK_INT >= 29) c.isHardwareAccelerated else {
                val n = c.name.lowercase()
                !n.startsWith("omx.google.") && !n.startsWith("c2.android.") && !n.contains(".sw.")
            }
        }.flatMap { it.supportedTypes.toList() }.map { it.lowercase() }
        buildList {
            if ("video/av01" !in hw) add("av01")
            if ("video/x-vnd.on2.vp9" !in hw) { add("vp9"); add("vp09") }
        }
    } catch (e: Exception) {
        emptyList()
    }

    /// Từ khoá khi Google Assistant mở app ("mở … trên MrT Tube").
    private fun searchQuery(i: Intent?): String? = when (i?.action) {
        Intent.ACTION_SEARCH, "com.google.android.gms.actions.SEARCH_ACTION", "android.media.action.MEDIA_PLAY_FROM_SEARCH" ->
            (i.getStringExtra(SearchManager.QUERY) ?: i.getStringExtra(SearchManager.USER_QUERY))
                .also { AudioFocus.log("TV gửi từ khoá: ${i.action} → $it") }
        Intent.ACTION_VIEW -> i.data?.takeIf { it.scheme == "mrttube" }?.lastPathSegment
        else -> null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        searchQuery(intent)?.let { focus.invokeMethod("query", it) }
    }

    private var micAt = 0L

    /// Nút micro / kính lúp trên remote → tìm giọng nói trong app (một lần bấm có thể tới bằng hai đường).
    private fun micPressed() {
        val now = System.currentTimeMillis()
        if (now - micAt < 1000) return
        micAt = now
        focus.invokeMethod("mic", null)
    }

    override fun onSearchRequested(): Boolean {
        if (!isTv) return super.onSearchRequested()
        micPressed()
        return true
    }

    /// TV: trang YouTube (WebView) hay giành mất phím của remote → luôn đưa phím về cho app xử lý.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (isTv && event.keyCode in micKeys) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                AudioFocus.log("Remote: nút micro (${event.keyCode})")
                micPressed()
            }
            return true
        }
        if (isTv && event.action == KeyEvent.ACTION_DOWN) {
            val flutter = findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)
            if (flutter != null && currentFocus !== flutter) flutter.requestFocus()
        }
        return super.dispatchKeyEvent(event)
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

    private fun reply(text: List<String>?) {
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
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 1800L)
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 1500L)
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS, 1500L)
    }

    /// Các câu nhận được, giữ thứ tự của máy nhận dạng (câu đầu là tin nhất), bỏ câu rỗng / tiếng ồn.
    private fun all(list: List<String>?) = list?.filter { it.trim().length >= 2 }

    /// Đầu màn hình ô tô thường có bộ nhận dạng riêng, kém tiếng Việt → ưu tiên của Google nếu có.
    private fun googleRecognizer(): ComponentName? {
        if (recognizerFailed) return null
        val now = Settings.Secure.getString(contentResolver, "voice_recognition_service") ?: ""
        if (now.startsWith("com.google.")) return null // mặc định đã là Google
        return packageManager.queryIntentServices(Intent(RecognitionService.SERVICE_INTERFACE), 0)
            .map { it.serviceInfo }
            .firstOrNull { it.packageName == "com.google.android.googlequicksearchbox" }
            ?.let { ComponentName(it.packageName, it.name) }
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
        val google = googleRecognizer()
        var opened = false
        var shown = false
        val t0 = System.currentTimeMillis()
        fun note(s: String) = AudioFocus.log("Micro +${(System.currentTimeMillis() - t0) / 100 / 10.0}s: $s")
        note("bộ nhận dạng " + (google?.packageName ?: Settings.Secure.getString(contentResolver, "voice_recognition_service")))
        recognizer = (if (google != null) SpeechRecognizer.createSpeechRecognizer(this, google)
        else SpeechRecognizer.createSpeechRecognizer(this)).apply {
            setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    opened = true
                    note("sẵn sàng")
                    channel.invokeMethod("ready", null)
                }
                override fun onBeginningOfSpeech() { note("bắt đầu nói") }
                override fun onRmsChanged(rmsdB: Float) { channel.invokeMethod("level", rmsdB.toDouble()) }
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() { note("nói xong") }
                override fun onError(error: Int) {
                    note("lỗi $error")
                    if (google != null && !opened && !recognizerFailed) {
                        recognizerFailed = true // không dùng được bộ của Google → bộ mặc định của máy
                        startListening()
                    } else if (isTv && !opened && error != SpeechRecognizer.ERROR_NO_MATCH && error != SpeechRecognizer.ERROR_SPEECH_TIMEOUT) {
                        // TV: micro nằm trên remote, nhiều máy chỉ mở được qua hộp thoại của Google.
                        try {
                            startActivityForResult(recognizerIntent(), voiceRequest)
                        } catch (e: ActivityNotFoundException) {
                            reply(null)
                        }
                    } else {
                        reply(null)
                    }
                }
                override fun onResults(results: Bundle?) {
                    note("chốt câu")
                    reply(all(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)))
                }
                override fun onPartialResults(partial: Bundle?) {
                    val t = partial?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                    if (t.isNullOrBlank()) return
                    if (!shown) note("chữ đầu tiên")
                    shown = true
                    channel.invokeMethod("partial", t)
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
        reply(if (resultCode == RESULT_OK) all(data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)) else null)
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        AudioFocus.log("Android đòi bộ nhớ: mức $level")
    }

    override fun onDestroy() {
        recognizer?.destroy()
        recognizer = null
        super.onDestroy()
    }
}

package com.adfree.adfree_tube

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import java.lang.reflect.InvocationHandler
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Method
import java.lang.reflect.Proxy

/**
 * Giữ nhạc chạy liền mạch khi xe báo xi nhan / chỉ đường / thông báo.
 *
 * WebView tự xin "audio focus" và tự DỪNG video mỗi khi nơi khác chiếm focus dù chỉ thoáng qua
 * (tiếng xi nhan), không có tuỳ chọn tắt. Ở đây yêu cầu focus của WebView được trả lời "đã cấp"
 * ngay trong app; app tự giữ focus thật thay cho nó và chỉ tạm dừng khi có cuộc gọi.
 *
 * Nếu máy không cho gắn (khác phiên bản Android) thì mọi thứ chạy như cũ, script trong trang
 * sẽ phát lại ngay khi bị dừng.
 */
object AudioFocus {
    private const val TAG = "MRT focus"
    private const val OWN = "MRT_OWN_FOCUS"

    /** Báo cho app: true = có cuộc gọi, tạm dừng; false = gọi xong, phát tiếp. */
    var onCall: ((Boolean) -> Unit)? = null

    /** Ghi vào "Nhật ký lỗi" trong app. */
    var onLog: ((String) -> Unit)? = null
    fun log(s: String) = main.post { onLog?.invoke(s) }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var app: Context
    private val am by lazy { app.getSystemService(Context.AUDIO_SERVICE) as AudioManager }
    private var wanted = false
    private var lost = false
    private var inCall = false

    private val listener = object : AudioManager.OnAudioFocusChangeListener {
        override fun onAudioFocusChange(change: Int) {
            Log.i(TAG, "change=$change")
            log("Âm thanh hệ thống: ${if (change > 0) "trả lại" else "nơi khác chiếm"} ($change) · mode ${am.mode}" +
                " · âm lượng ${am.getStreamVolume(AudioManager.STREAM_MUSIC)}${if (am.isStreamMute(AudioManager.STREAM_MUSIC)) " · TẮT TIẾNG" else ""}")
            when (change) {
                AudioManager.AUDIOFOCUS_GAIN -> {
                    lost = false
                    endCall()
                }
                AudioManager.AUDIOFOCUS_LOSS, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    lost = true
                    main.removeCallbacks(watch)
                    watch.run()
                }
            }
        }

        // Nằm trong mã nhận dạng gửi kèm yêu cầu → phân biệt với yêu cầu của WebView.
        override fun toString() = OWN
    }

    /** Trong lúc mất focus: có cuộc gọi thì dừng, hết gọi thì phát tiếp; còn lại vẫn phát. */
    private val watch = object : Runnable {
        override fun run() {
            if (!wanted) return
            if (am.mode != AudioManager.MODE_NORMAL) {
                if (!inCall) {
                    inCall = true
                    onCall?.invoke(true)
                }
            } else {
                endCall()
            }
            if (lost || inCall) main.postDelayed(this, 500)
        }
    }

    private fun endCall() {
        if (!inCall) return
        inCall = false
        onCall?.invoke(false)
    }

    @Suppress("DEPRECATION")
    private fun hold() {
        wanted = true
        val r = am.requestAudioFocus(listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        if (r == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) lost = false
    }

    @Suppress("DEPRECATION")
    private fun release() {
        // Đang gọi điện: WebView nhả focus vì app vừa tạm dừng → vẫn giữ để biết lúc gọi xong.
        if (inCall) return
        wanted = false
        lost = false
        main.removeCallbacks(watch)
        am.abandonAudioFocus(listener)
    }

    @SuppressLint("PrivateApi", "DiscouragedPrivateApi")
    fun install(context: Context) {
        app = context
        if (Log.isLoggable("MRT_NOHOOK", Log.DEBUG)) return // chỉ để thử: so sánh khi không gắn
        try {
            val sm = Class.forName("android.os.ServiceManager")
            val real = sm.getMethod("getService", String::class.java).invoke(null, Context.AUDIO_SERVICE) as IBinder
            val service = Class.forName("android.media.IAudioService\$Stub")
                .getMethod("asInterface", IBinder::class.java).invoke(null, real)!!
            val iface = Class.forName("android.media.IAudioService")

            val hooked = Proxy.newProxyInstance(iface.classLoader, arrayOf(iface), InvocationHandler { _, m, args ->
                val focus = m.name == "requestAudioFocus" || m.name == "abandonAudioFocus"
                if (focus && args?.any { it is String && it.contains(OWN) } != true) {
                    val request = m.name == "requestAudioFocus"
                    main.post { if (request) hold() else release() }
                    return@InvocationHandler AudioManager.AUDIOFOCUS_REQUEST_GRANTED
                }
                call(service, m, args)
            })
            val binder = Proxy.newProxyInstance(IBinder::class.java.classLoader, arrayOf(IBinder::class.java)) { _, m, args ->
                if (m.name == "queryLocalInterface") hooked else call(real, m, args)
            } as IBinder

            val cache = sm.getDeclaredField("sCache").apply { isAccessible = true }
            @Suppress("UNCHECKED_CAST")
            (cache.get(null) as MutableMap<String, IBinder>)[Context.AUDIO_SERVICE] = binder
            Log.i(TAG, "installed")
        } catch (e: Throwable) {
            Log.w(TAG, "not installed", e)
        }
    }

    private fun call(target: Any, m: Method, args: Array<out Any?>?): Any? =
        try {
            if (args == null) m.invoke(target) else m.invoke(target, *args)
        } catch (e: InvocationTargetException) {
            throw e.targetException
        }
}

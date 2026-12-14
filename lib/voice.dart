// Tìm kiếm bằng giọng nói (Android / Android TV): nhận dạng ngay trong app, hiện chữ trong lúc nói.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class Voice {
  static const _ch = MethodChannel('mrt/voice');
  static bool get supported => Platform.isAndroid;

  static final partial = ValueNotifier<String>('');
  static final level = ValueNotifier<double>(0);
  static final ready = ValueNotifier<bool>(false);

  static String _prefix = '';

  static void _init() {
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'partial':
          partial.value = '$_prefix ${call.arguments}'.trim();
        case 'level':
          level.value = (call.arguments as num).toDouble();
        case 'ready':
          ready.value = true;
      }
    });
  }

  static final _endWord = RegExp(
    r'[\s,.!?]+(?:ok|oke|okê|okay|okey|o\.?\s?k\.?|ô[\s-]?kê|go|gô)[\s,.!?]*$',
    caseSensitive: false,
    unicode: true,
  );

  /// Bỏ chữ kết thúc "OK" / "GO" ở cuối câu. Trả về null nếu câu chưa có chữ kết thúc.
  static String? stripEndWord(String s) {
    final m = _endWord.firstMatch(s);
    if (m == null) return null;
    final t = s.substring(0, m.start).trim();
    return t.isEmpty ? null : t;
  }

  static bool _finish = false;

  /// Nút "Tìm ngay": dừng nghe và tìm với những gì đã nghe được.
  static void finishNow() {
    _finish = true;
    _ch.invokeMethod('cancel');
  }

  /// Hiện hộp thoại "Đang nghe…", nghe tới khi có "OK"/"GO" ở cuối câu, bấm "Tìm ngay",
  /// hoặc im lặng. Trả về câu đã nói; null nếu không nghe rõ; '' nếu người dùng huỷ.
  /// Ném lỗi nếu thiết bị không hỗ trợ hoặc chưa cho phép micro.
  static Future<String?> listen(BuildContext context) async {
    _init();
    partial.value = '';
    _finish = false;
    final nav = Navigator.of(context);
    var open = true, cancelled = false;
    showDialog<void>(context: context, builder: (_) => const _ListeningDialog()).then((_) {
      if (open) {
        open = false;
        cancelled = true;
        _ch.invokeMethod('cancel'); // người dùng bấm Huỷ / Back
      }
    });
    var heard = ''; // phần đã chốt ở các lượt nghe trước (nghỉ giữa câu vẫn nghe tiếp)
    Timer? endTimer;
    void onPartial() {
      endTimer?.cancel();
      // Chờ câu ổn định một chút: "gò công" có lúc hiện tạm thành "go".
      if (stripEndWord(partial.value) != null) {
        endTimer = Timer(const Duration(milliseconds: 700), finishNow);
      }
    }

    partial.addListener(onPartial);
    try {
      while (true) {
        ready.value = false;
        level.value = 0;
        _prefix = heard;
        final raw = (await _ch.invokeMethod<String>('listen') ?? '').trim();
        if (cancelled) return '';
        final text = raw.isNotEmpty ? '$heard $raw'.trim() : partial.value.trim();
        final done = stripEndWord(text);
        if (done != null) return done;
        // ready = false: đã dùng hộp thoại của Google (tự kết thúc) → không nghe lại.
        if (_finish || !ready.value || text == heard) return text.isEmpty ? null : text;
        heard = text;
        partial.value = text;
      }
    } finally {
      endTimer?.cancel();
      partial.removeListener(onPartial);
      if (open) {
        open = false;
        nav.pop();
      }
    }
  }
}

class _ListeningDialog extends StatelessWidget {
  const _ListeningDialog();
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ValueListenableBuilder<double>(
            valueListenable: Voice.level,
            builder: (_, l, _) {
              final s = 1 + (l.clamp(0, 10) / 10) * 0.35;
              return AnimatedScale(
                scale: s,
                duration: const Duration(milliseconds: 120),
                child: const CircleAvatar(
                    radius: 40, backgroundColor: Colors.redAccent, child: Icon(Icons.mic, size: 44, color: Colors.white)),
              );
            },
          ),
          const SizedBox(height: 20),
          ValueListenableBuilder<bool>(
            valueListenable: Voice.ready,
            builder: (_, r, _) => Text(r ? 'Đang nghe… nói tên bài hát rồi nói "OK" hoặc "GO" để tìm' : 'Đang mở micro…',
                textAlign: TextAlign.center),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<String>(
            valueListenable: Voice.partial,
            builder: (_, p, _) => Text(p,
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Huỷ')),
        const FilledButton(autofocus: true, onPressed: Voice.finishNow, child: Text('Tìm ngay')),
      ],
    );
  }
}

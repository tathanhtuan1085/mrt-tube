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
    r'[\s,.!?]+(?:ok|oke|okê|okay|okey|o\.?\s?k\.?|ô[\s-]?kê|go|gô|gâu|tìm(?:\s+(?:đi|kiếm|nhé|nha|giúp))?)[\s,.!?]*$',
    caseSensitive: false,
    unicode: true,
  );

  /// Bỏ chữ kết thúc "TÌM" / "OK" / "GO" ở cuối câu. Trả về null nếu câu chưa có chữ kết thúc.
  static String? stripEndWord(String s) {
    final m = _endWord.firstMatch(s);
    if (m == null) return null;
    final t = clean(s.substring(0, m.start));
    return t.isEmpty ? null : t;
  }

  // Câu lệnh ở đầu câu ("tìm bài…", "mở bài…", "cho tôi nghe…") — không phải tên bài.
  static final _lead = RegExp(
    r'^(?:hãy\s+|làm ơn\s+)*(?:(?:cho (?:tôi|tui|anh|em|mình) nghe|mở cho (?:tôi|tui|anh|em|mình)|tìm kiếm)\s+(?:(?:bài hát|bài|ca khúc|nhạc|video)\s+(?:của\s+)?)?|(?:tìm|mở|bật|phát|nghe|kiếm)\s+(?:bài hát|bài|ca khúc|video)\s+(?:của\s+)?)',
    caseSensitive: false,
    unicode: true,
  );
  // Tiếng đệm / tiếng ồn hay bị nhận thành chữ.
  static final _filler = RegExp(
    r'(?<![\p{L}])(?:ừm|ừ|ờm|ờ|ơ|à|ạ|hmm|hm|uh|um|ừ thì|thì là)(?![\p{L}])',
    caseSensitive: false,
    unicode: true,
  );
  // Từ hay bị nghe sai → chữ đúng để tìm trên YouTube.
  static final _fix = <RegExp, String>{
    RegExp(r'\b(?:rì|ri|rề)\s?(?:mix|mít|mích)\b', caseSensitive: false, unicode: true): 'remix',
    RegExp(r'bô\s?lê\s?r[ôo]', caseSensitive: false, unicode: true): 'bolero',
    RegExp(r'(?:ca|cà|ka)\s?ra\s?(?:ô|o)\s?(?:kê|ke)', caseSensitive: false, unicode: true): 'karaoke',
    RegExp(r'\b(?:lai|lài)\s?(?:sô|show)\b', caseSensitive: false, unicode: true): 'live show',
    RegExp(r'\bmi\s?vi\b', caseSensitive: false, unicode: true): 'MV',
    RegExp(r'\b(?:lô|lo)\s?(?:phai|fi)\b', caseSensitive: false, unicode: true): 'lofi',
  };

  /// Làm sạch câu nói: bỏ câu lệnh đầu câu, tiếng đệm, dấu câu; sửa từ hay nghe sai.
  static String clean(String s) {
    var t = s.replaceAll(RegExp(r'[,.!?;:"“”]+'), ' ');
    t = t.replaceAll(_filler, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceFirst(_lead, '').trim();
    _fix.forEach((k, v) => t = t.replaceAll(k, v));
    // Chỉ còn 1 ký tự (tiếng ồn) → coi như chưa nghe được gì.
    return t.replaceAll(RegExp(r'\s+'), ' ').trim().length < 2 ? '' : t.trim();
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
        if (_finish || !ready.value || text == heard) {
          final c = clean(text);
          return c.isEmpty ? null : c;
        }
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
            builder: (_, r, _) => Text(r ? 'Đang nghe… nói tên bài hát rồi nói "TÌM", "OK" hoặc "GO"' : 'Đang mở micro…',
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

// Tìm kiếm bằng giọng nói (Android / Android TV): nhận dạng ngay trong app, hiện chữ trong lúc nói.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diag.dart';
import 'voice_fix.dart';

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
    r'[\s,.!?]+(?:ok|oke|okê|okay|okey|o\.?\s?k\.?|ô[\s-]?kê|go|gô|gâu|(?:tìm|dìm|gìm|rìm|đìm|kìm|tiềm)(?:\s+(?:đi|kiếm|nhé|nha|giúp))?)[\s,.!?]*$',
    caseSensitive: false,
    unicode: true,
  );

  /// "tìm" cũng hay bị nghe thành chữ có thể nằm trong tên bài ("trái tim") → chỉ thử bỏ, rồi để
  /// VoiceFix đối chiếu câu nào có thật.
  static final _maybeEnd = RegExp(r'\s+(?:tim|chìm|tin|kim|tiền|tình|gâu|gồ|cồ)$', caseSensitive: false, unicode: true);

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
  // Chỉ bỏ ở đầu / cuối câu: giữa câu có thể là chữ của tên bài ("À ơi", "Ơ kìa").
  static final _filler = RegExp(
    r'^(?:(?:ừ thì|ừm|ừ|ờm|ờ|à(?! ơi)|hmm|hm|uh|um)(?![\p{L}])\s*)+|(?:\s+(?:ừm|ừ|ờm|ờ|ơ|à|ạ|hmm|hm|uh|um))+$',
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
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll(_filler, '').trim();
    t = t.replaceFirst(_lead, '').trim();
    _fix.forEach((k, v) => t = t.replaceAll(k, v));
    // Chỉ còn 1 ký tự (tiếng ồn) → coi như chưa nghe được gì.
    return t.replaceAll(RegExp(r'\s+'), ' ').trim().length < 2 ? '' : t.trim();
  }

  static bool _finish = false;

  /// Nút "Tìm ngay" / nói chữ kết thúc: ngừng thu âm nhưng CHỜ máy chốt câu cuối (đúng hơn chữ
  /// hiện tạm nhiều). Quá 2 giây chưa chốt thì dùng chữ đang hiện.
  static void finishNow() {
    if (_finish) return;
    _finish = true;
    _ch.invokeMethod('stop');
    _stopTimer = Timer(const Duration(seconds: 2), () => _ch.invokeMethod('cancel'));
  }

  static Timer? _stopTimer;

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
      } else if (partial.value.trim().split(RegExp(r'\s+')).length >= 2) {
        // Xe ồn (máy nổ, điều hoà): máy tưởng vẫn đang nói nên không tự chốt câu.
        // Chữ đứng yên 1,5 giây là đã nói xong.
        endTimer = Timer(const Duration(milliseconds: 1500), finishNow);
      }
    }

    partial.addListener(onPartial);
    try {
      while (true) {
        ready.value = false;
        level.value = 0;
        _prefix = heard;
        // Các cách nghe được, câu đầu là câu máy tin nhất.
        final all = [
          for (final s in await _ch.invokeListMethod<String>('listen') ?? const <String>[])
            if (s.trim().isNotEmpty) '$heard ${s.trim()}'.trim(),
        ];
        _stopTimer?.cancel();
        if (cancelled) return '';
        final text = all.isNotEmpty ? all.first : partial.value.trim();
        // Bỏ chữ kết thúc + làm sạch từng cách nghe, rồi chọn câu đúng (sửa chữ đồng âm).
        Future<String?> choose() async {
          final c = [
            for (final s in all.isEmpty ? [text] : all)
              if ((stripEndWord(s) ?? clean(s)) case final t when t.isNotEmpty) t,
          ];
          if (c.isEmpty) return null;
          final cut = clean(c.first.replaceFirst(_maybeEnd, ''));
          if (cut.isNotEmpty && cut != c.first) c.insert(1, cut);
          Diag.add('Giọng nói: ${c.join(' | ')}');
          final r = await VoiceFix.best(c);
          return cancelled ? '' : r;
        }

        if (stripEndWord(text) != null) return await choose();
        // ready = false: đã dùng hộp thoại của Google (tự kết thúc) → không nghe lại.
        // Từ 2 chữ trở lên rồi ngừng nói → tìm luôn, không bắt chờ thêm một lượt nghe nữa.
        if (_finish || !ready.value || text == heard || text.split(RegExp(r'\s+')).length >= 2) {
          return await choose();
        }
        heard = text;
        partial.value = text;
      }
    } finally {
      endTimer?.cancel();
      _stopTimer?.cancel();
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

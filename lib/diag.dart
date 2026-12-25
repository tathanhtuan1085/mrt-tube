// Nhật ký lỗi: ghi lại lúc nhạc bị khựng và chuyện gì xảy ra quanh đó (app bị che, xe chiếm âm
// thanh, xe gửi lệnh dừng, mạng hết bộ đệm...). Chỉ nằm trong máy, không gửi đi đâu.
import 'package:flutter/material.dart';

class Diag {
  static final List<String> _lines = [];
  static List<String> get lines => _lines;

  static void add(String s) {
    final t = DateTime.now().toIso8601String().substring(11, 19);
    _lines.add('$t  $s');
    if (_lines.length > 200) _lines.removeAt(0);
    debugPrint('MRT log $s');
  }

  static DateTime? _at;
  static double _pos = 0;
  static bool _playing = false, _stalled = false;
  static String _q = '', _vid = '';

  static void reset() => _at = null;

  /// Gọi mỗi giây với trạng thái trang phát; tự nhận ra lúc nhạc đứng / chạy lại.
  static void tick(Map m, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final pos = ((m['pos'] as num?) ?? 0).toDouble();
    final playing = m['playing'] == true;
    final q = '${m['q']}', vid = '${m['vid']}';
    final last = _at;
    final same = vid == _vid && last != null;
    String facts() => 'đệm ${m['buf']}s · rs${m['rs']} ns${m['ns']} · $q · ${m['eq']} · chờ${m['wt']} ngắt${m['cut']}';
    if (same) {
      final dt = at.difference(last).inMilliseconds / 1000;
      final dp = pos - _pos;
      if (dt > 3) add('Trang bị treo ${dt.toStringAsFixed(1)}s, nhạc chạy ${dp.toStringAsFixed(1)}s');
      if (_playing != playing) add(playing ? 'Phát' : 'Dừng · ${facts()}');
      if (_q != q && q.isNotEmpty) add('Hình $_q → $q');
      final stalled = playing && _playing && dt > 0.5 && dp >= 0 && dp < dt * 0.5;
      if (stalled && !_stalled) add('KHỰNG ở ${pos.toStringAsFixed(0)}s · ${facts()}');
      if (!stalled && _stalled) add('Chạy lại · ${facts()}');
      _stalled = stalled;
    } else {
      _stalled = false;
    }
    _at = at;
    _pos = pos;
    _playing = playing;
    _q = q;
    _vid = vid;
  }

  static Future<void> show(BuildContext context) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Nhật ký lỗi'),
          content: SizedBox(
            width: 700,
            child: SingleChildScrollView(
              reverse: true, // mới nhất nằm dưới cùng, hiện sẵn
              child: Text(_lines.isEmpty ? 'Chưa có gì.' : _lines.join('\n'),
                  style: const TextStyle(fontSize: 13, height: 1.35)),
            ),
          ),
          actions: [
            TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
          ],
        ),
      );
}

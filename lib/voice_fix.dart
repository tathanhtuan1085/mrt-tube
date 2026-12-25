// Sửa chữ đồng âm do máy nghe nhầm ("lạc chôi" → "lạc trôi", "dừng lá thấp" → "rừng lá thấp"):
// đối chiếu với gợi ý tìm kiếm của YouTube, chỉ đổi khi hai câu ĐỌC GIỐNG NHAU.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'eq.dart' show Eq;

class VoiceFix {
  static List<String> _words(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim().split(' ');
  static String _norm(String s) => _words(s).join(' ');

  /// Âm đọc của một chữ, gộp các âm hay lẫn: ch/tr, s/x, d/gi/r, l/n, dấu thanh, n/ng và t/c cuối.
  static String _sound(String word) {
    // Giữ đ khác d (không ai đọc lẫn hai âm này).
    var w = word.startsWith('đ') ? 'D${Eq.unaccent(word.substring(1))}' : Eq.unaccent(word);
    if (w == 'gi') return 'zi';
    w = w
        .replaceFirst(RegExp(r'^(?:tr|ch)'), 'C')
        .replaceFirst(RegExp(r'^[sx]'), 'S')
        .replaceFirst(RegExp(r'^gi(?=[aeouy])'), 'Z')
        .replaceFirst(RegExp(r'^gi'), 'Zi')
        .replaceFirst(RegExp(r'^[dr]'), 'Z')
        .replaceFirst(RegExp(r'^l|^n(?![gh])'), 'L')
        .replaceFirst(RegExp(r'^ngh'), 'ng')
        .replaceFirst(RegExp(r'^gh'), 'g')
        .replaceFirst(RegExp(r'^k(?!h)'), 'c')
        .replaceFirst(RegExp(r'ng$'), 'n')
        .replaceFirst(RegExp(r'c$'), 't');
    return w.replaceAll('y', 'i');
  }

  static String sound(String s) => _words(s).map(_sound).join(' ');

  /// Chọn câu đúng nhất. [heard]: các cách nghe được, câu đầu là câu máy tin nhất.
  /// [suggest]: gợi ý của YouTube cho từng câu (cùng thứ tự).
  static String pick(List<String> heard, List<List<String>> suggest) {
    final first = heard.first;
    final n = _words(first).length;
    final known = suggest.isEmpty ? const <String>[] : suggest.first;
    // Gợi ý xếp theo độ phổ biến: câu đầu tiên trùng hoặc đọc giống hệt là câu đúng.
    for (final s in known) {
      final w = _words(s);
      if (w.length < n) continue;
      final head = w.take(n).join(' ');
      if (head == _norm(first)) return first;
      if (n >= 2 && sound(head) == sound(first)) return head;
    }
    // Cách nghe thứ 2, 3… mới là câu quen thuộc.
    for (var i = 1; i < heard.length && i < suggest.length; i++) {
      if (suggest[i].any((s) => _norm(s) == _norm(heard[i]))) return heard[i];
    }
    return first;
  }

  static Future<List<String>> _ask(http.Client c, String q) async {
    try {
      final r = await c.get(Uri.https('suggestqueries.google.com', '/complete/search',
          {'client': 'firefox', 'ds': 'yt', 'hl': 'vi', 'gl': 'vn', 'oe': 'utf-8', 'q': q})).timeout(
        const Duration(milliseconds: 1500),
      );
      if (r.statusCode != 200) return const [];
      return [for (final x in (jsonDecode(utf8.decode(r.bodyBytes)) as List)[1] as List) '$x'];
    } catch (_) {
      return const []; // mạng chậm / lỗi → dùng nguyên câu nghe được
    }
  }

  static Future<String> best(List<String> heard) async {
    final list = heard.toSet().take(4).toList();
    final c = http.Client();
    try {
      return pick(list, await Future.wait(list.map((q) => _ask(c, q))));
    } finally {
      c.close();
    }
  }
}

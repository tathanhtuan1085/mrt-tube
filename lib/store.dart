// Lưu lịch sử xem và cài đặt trên máy (không gửi đi đâu).
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';
import 'yt_search.dart';

enum PlayMode { hd, native }

class Store {
  static late SharedPreferences _p;
  static Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    lib = Library(
      read: _p.getString,
      write: (k, v) => v == null ? _p.remove(k) : _p.setString(k, v),
      oldFavorites: _list('favorites'),
    );
  }

  /// Yêu thích + playlist (đồng bộ giữa các máy).
  static late Library lib;

  /// hd = trình phát YouTube nhúng + chặn quảng cáo; native = trình phát gốc 360p.
  static PlayMode get mode => _p.getString('mode') == 'native' ? PlayMode.native : PlayMode.hd;
  static set mode(PlayMode v) => _p.setString('mode', v.name);

  /// Hết bài tự phát bài gợi ý tiếp theo (mặc định bật — nghe nhạc liên tục).
  /// Màn hình chào: ảnh (đường dẫn tệp, null = ảnh mặc định) và hai dòng lời chào.
  static const introLine1Default = 'App MrT được dùng để nghe nhạc YouTube không chứa quảng cáo.';
  static const introLine2Default = 'Được viết để tặng Vợ Cồ khi nấu cơm không bị mất cảm xúc.';
  static String get introLine1 => _p.getString('introLine1') ?? introLine1Default;
  static set introLine1(String v) => _p.setString('introLine1', v);
  static String get introLine2 => _p.getString('introLine2') ?? introLine2Default;
  static set introLine2(String v) => _p.setString('introLine2', v);
  static String? get introPhoto => _p.getString('introPhoto');
  static set introPhoto(String? v) => v == null ? _p.remove('introPhoto') : _p.setString('introPhoto', v);

  static bool get autoNext => _p.getBool('autoNext') ?? true;
  static set autoNext(bool v) => _p.setBool('autoNext', v);

  static List<VideoItem> get history {
    final raw = _p.getStringList('history') ?? const [];
    return raw.map((s) => VideoItem.fromJson(jsonDecode(s) as Map<String, dynamic>)).toList();
  }

  static void addHistory(VideoItem v) {
    if (v.title.isEmpty) return;
    final list = history.where((e) => e.id != v.id).toList()..insert(0, v);
    _p.setStringList('history', list.take(200).map((e) => jsonEncode(e.toJson())).toList());
  }

  static void clearHistory() => _p.remove('history');

  static List<VideoItem> _list(String key) => (_p.getStringList(key) ?? const [])
      .map((s) => VideoItem.fromJson(jsonDecode(s) as Map<String, dynamic>))
      .toList();
  static void _saveList(String key, Iterable<VideoItem> l) =>
      _p.setStringList(key, l.map((e) => jsonEncode(e.toJson())).toList());

  /// Danh sách yêu thích (bài mới thêm ở đầu).
  static List<VideoItem> get favorites => lib.favorites;
  static bool isFavorite(String id) => lib.isFavorite(id);

  /// Thêm / bỏ yêu thích. Trả về trạng thái mới.
  static bool toggleFavorite(VideoItem v) => lib.toggleFavorite(v);

  /// Tự chỉnh âm theo thể loại (mặc định bật).
  static bool get eqAuto => _p.getBool('eqAuto') ?? true;
  static set eqAuto(bool v) => _p.setBool('eqAuto', v);

  /// Chất lượng hình trên TV: 'auto' hoặc mức tối đa (hd1080, hd720, large, medium).
  static String get tvQuality => _p.getString('tvQuality') ?? 'auto';
  static set tvQuality(String v) => _p.setString('tvQuality', v);

  /// Chỉ nghe (che hình, video 144p) cho đỡ tốn pin.
  static bool get audioOnly => _p.getBool('audioOnly') ?? false;
  static set audioOnly(bool v) => _p.setBool('audioOnly', v);

  /// Mức chỉnh âm: 0 Nhẹ, 1 Vừa, 2 Mạnh.
  static int get eqLevel => _p.getInt('eqLevel') ?? 1;
  static set eqLevel(int v) => _p.setInt('eqLevel', v);

  /// Nghe qua loa ngoài có loa trầm (sub), ví dụ loa ô tô: giảm tăng trầm.
  static bool get speakerCar => _p.getBool('speakerCar') ?? false;
  static set speakerCar(bool v) => _p.setBool('speakerCar', v);

  /// Thể loại chọn tay (tên Genre); null = tự đoán theo tên bài.
  static String? get eqGenre => _p.getString('eqGenre');
  static set eqGenre(String? v) => v == null ? _p.remove('eqGenre') : _p.setString('eqGenre', v);

  // ---- Nghe tiếp chỗ đang dừng: id → giây (giữ 150 bài gần nhất) ----
  static Map<String, int>? _pos;
  static Map<String, int> get _positions => _pos ??= {
    for (final e in (jsonDecode(_p.getString('positions') ?? '{}') as Map).entries) '${e.key}': (e.value as num).toInt(),
  };

  /// Vị trí đã nghe dở (null nếu nghe từ đầu).
  static Duration? resumeAt(String id) {
    final s = _positions[id];
    return s == null ? null : Duration(seconds: s);
  }

  /// Lưu vị trí. Bài ngắn, mới nghe vài giây hoặc gần hết bài thì không lưu (lần sau nghe từ đầu).
  static void savePosition(String id, Duration pos, Duration dur) {
    final m = _positions;
    final keep = dur.inSeconds >= 90 && pos.inSeconds >= 15 && pos < dur - const Duration(seconds: 20);
    final old = m.remove(id);
    if (keep) {
      m[id] = pos.inSeconds; // đưa lên cuối = mới nhất
      while (m.length > 150) {
        m.remove(m.keys.first);
      }
    } else if (old == null) {
      return;
    }
    _p.setString('positions', jsonEncode(m));
  }

  // ---- Bộ nhớ đệm các nhóm nhạc trang chủ (mở app hiện ngay, cập nhật sau) ----
  static List<VideoItem>? cachedGroup(String name) {
    final l = _list('group:$name');
    return l.isEmpty ? null : l;
  }

  static void cacheGroup(String name, List<VideoItem> l) {
    if (l.isEmpty) return;
    _saveList('group:$name', l);
  }
}

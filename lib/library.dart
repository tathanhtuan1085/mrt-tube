// Thư viện cá nhân: Yêu thích + playlist, lưu trên máy và đồng bộ giữa các thiết bị bằng mã.
//
// Mỗi bài / playlist là một bản ghi {v: dữ liệu (null = đã xoá), t: lúc sửa}. Hai máy cùng sửa một bản
// ghi thì bản sửa sau thắng; các bản ghi khác nhau được gộp lại. Mất mạng vẫn sửa được, có mạng thì gửi.
//   f:<video>            bài yêu thích   {…video, o: thứ tự}
//   p:<playlist>         playlist        {n: tên, o: thứ tự}
//   i:<playlist>:<video> bài trong playlist
// Phía máy chủ (Supabase, dự án "mrt-tube"): các hàm mrt_create / join / sync / rotate / leave.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'diag.dart';
import 'yt_search.dart';

class Playlist {
  final String id;
  final String name;
  const Playlist(this.id, this.name);
}

class SyncError implements Exception {
  final String message;
  final bool network; // mất mạng: tự thử lại được
  const SyncError(this.message, {this.network = false});
  @override
  String toString() => message;
}

/// Gọi một hàm trên máy chủ, trả về JSON.
typedef Rpc = Future<Map<String, dynamic>> Function(String fn, Map<String, dynamic> args);

Future<Map<String, dynamic>> _supabase(String fn, Map<String, dynamic> args) async {
  // Khoá công khai (publishable): chỉ gọi được các hàm mrt_*, không đọc được bảng nào.
  const key = 'sb_publishable_PUPaHd6JtNYw_KiWnggIaw_o8JzVEsP';
  final r = await http
      .post(Uri.parse('https://syrcczqirkqzskgaymsm.supabase.co/rest/v1/rpc/$fn'),
          headers: {'apikey': key, 'Content-Type': 'application/json'}, body: jsonEncode(args))
      .timeout(const Duration(seconds: 12));
  if (r.statusCode != 200) throw SyncError('Máy chủ báo lỗi ${r.statusCode}');
  return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
}

class Library {
  final String? Function(String key) _read;
  final void Function(String key, String? value) _write;
  final Rpc _rpc;
  final int Function() _clock;

  /// Mạng chập chờn (xe chạy, điện thoại chuyển Wi-Fi ↔ 5G): chờ bấy nhiêu giây rồi thử lại.
  final List<int> retry;

  Library({
    required String? Function(String key) read,
    required void Function(String key, String? value) write,
    Rpc? rpc,
    int Function()? clock,
    this.retry = const [1, 3],
    List<VideoItem> oldFavorites = const [],
  })  : _read = read,
        _write = write,
        _rpc = rpc ?? _supabase,
        _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    final raw = _read('lib');
    if (raw != null) {
      (jsonDecode(raw) as Map<String, dynamic>).forEach((k, e) => _rec[k] = (v: e['v'] as Map<String, dynamic>?, t: e['t'] as int));
      _dirty.addAll((jsonDecode(_read('libDirty') ?? '[]') as List).cast<String>());
    } else {
      // Lần đầu dùng bản có playlist: chuyển danh sách Yêu thích cũ sang.
      for (final (i, v) in oldFavorites.indexed) {
        _rec['f:${v.id}'] = (v: {...v.toJson(), 'o': oldFavorites.length - i}, t: 1);
      }
      _dirty.addAll(_rec.keys);
      _save();
    }
    _skew = int.tryParse(_read('libSkew') ?? '') ?? 0;
  }

  final Map<String, ({Map<String, dynamic>? v, int t})> _rec = {};
  final Set<String> _dirty = {}; // sửa trên máy này, chưa gửi
  int _skew = 0; // giờ máy chủ − giờ máy (màn hình ô tô hay sai giờ)

  /// Tăng mỗi khi danh sách đổi (kể cả do máy khác) → màn hình vẽ lại.
  final changed = ValueNotifier<int>(0);

  void _save() {
    _write('lib', jsonEncode({for (final e in _rec.entries) e.key: {'v': e.value.v, 't': e.value.t}}));
    _write('libDirty', jsonEncode(_dirty.toList()));
  }

  void _set(Map<String, Map<String, dynamic>?> changes) {
    changes.forEach((k, v) {
      _rec[k] = (v: v, t: max(_clock() + _skew, (_rec[k]?.t ?? 0) + 1));
      _dirty.add(k);
    });
    _save();
    changed.value++;
    if (linked) {
      _later?.cancel();
      _later = Timer(const Duration(seconds: 2), syncQuietly);
    }
  }

  Iterable<(String, Map<String, dynamic>)> _live(String prefix) sync* {
    for (final e in _rec.entries) {
      if (e.value.v != null && e.key.startsWith(prefix)) yield (e.key, e.value.v!);
    }
  }

  List<(String, Map<String, dynamic>)> _sorted(String prefix) => _live(prefix).toList()
    ..sort((a, b) {
      final c = (a.$2['o'] as num? ?? 0).compareTo(b.$2['o'] as num? ?? 0);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });

  // ---- Yêu thích (bài mới thêm ở đầu) ----
  List<VideoItem> get favorites => [for (final e in _sorted('f:').reversed) VideoItem.fromJson(e.$2)];
  bool isFavorite(String id) => _rec['f:$id']?.v != null;

  /// Thêm / bỏ yêu thích. Trả về trạng thái mới.
  bool toggleFavorite(VideoItem v) {
    final add = !isFavorite(v.id);
    _set({'f:${v.id}': add ? {...v.toJson(), 'o': _clock() + _skew} : null});
    return add;
  }

  // ---- Playlist ----
  List<Playlist> get playlists =>
      [for (final (k, v) in _sorted('p:')) Playlist(k.substring(2), '${v['n']}')];
  String? playlistName(String id) => _rec['p:$id']?.v?['n'] as String?;
  List<VideoItem> songs(String id) => [for (final e in _sorted('i:$id:')) VideoItem.fromJson(e.$2)];
  bool inPlaylist(String id, String video) => _rec['i:$id:$video']?.v != null;

  Playlist createPlaylist(String name) {
    const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    final id = List.generate(10, (_) => abc[r.nextInt(abc.length)]).join();
    _set({'p:$id': {'n': _name(name), 'o': _clock() + _skew}});
    return Playlist(id, _name(name));
  }

  static String _name(String s) {
    s = s.trim();
    return s.isEmpty ? 'Playlist' : String.fromCharCodes(s.runes.take(60));
  }

  void renamePlaylist(String id, String name) {
    final v = _rec['p:$id']?.v;
    if (v != null) _set({'p:$id': {...v, 'n': _name(name)}});
  }

  void deletePlaylist(String id) => _set({'p:$id': null, for (final (k, _) in _live('i:$id:')) k: null});

  void addSong(String id, VideoItem v) {
    if (inPlaylist(id, v.id)) return;
    final l = _sorted('i:$id:');
    final last = l.isEmpty ? 0 : l.last.$2['o'] as num? ?? 0;
    _set({'i:$id:${v.id}': {...v.toJson(), 'o': last + 1}});
  }

  void removeSong(String id, String video) => _set({'i:$id:$video': null});

  /// Chuyển bài từ vị trí [from] tới [to] (vị trí sau khi đã nhấc bài ra).
  void moveSong(String id, int from, int to) {
    final l = _sorted('i:$id:');
    if (from < 0 || from >= l.length) return;
    l.insert(to.clamp(0, l.length - 1), l.removeAt(from));
    _set({
      for (final (i, (k, v)) in l.indexed)
        if (v['o'] != i + 1) k: {...v, 'o': i + 1},
    });
  }

  // ---- Đồng bộ ----
  String? get code => _read('syncCode');
  bool get linked => _read('syncToken') != null;
  /// Tăng sau mỗi lần đồng bộ, được hay không → trang Đồng bộ hiện đúng tình trạng mới nhất.
  final status = ValueNotifier<int>(0);
  int _fails = 0;
  DateTime? lastSync;
  String? lastError;
  Timer? _later;
  Future<void>? _running;

  static String pretty(String code) => code.replaceAllMapped(RegExp(r'.{4}(?=.)'), (m) => '${m[0]} ');

  Future<Map<String, dynamic>> _call(String fn, Map<String, dynamic> args) async {
    final Map<String, dynamic> r;
    try {
      r = await _rpc(fn, args);
    } on SyncError {
      rethrow;
    } catch (e) {
      Diag.add('Đồng bộ: $fn lỗi ${e.runtimeType} $e');
      throw const SyncError('Máy này chưa kết nối được tới máy chủ.', network: true);
    }
    switch (r['err']) {
      case null:
        return r;
      case 'code':
        throw const SyncError('Mã không đúng, xem lại trên máy kia nhé.');
      case 'busy':
        throw const SyncError('Nhập sai quá nhiều lần, chờ 10 phút rồi thử lại.');
      case 'full':
        throw const SyncError('Danh sách đã đầy (quá 8000 bài).');
      case 'token':
        unlinkLocal();
        throw const SyncError('Mã đồng bộ đã được đổi ở máy khác. Nhập mã mới để dùng tiếp.');
      default:
        throw SyncError('Lỗi đồng bộ (${r['err']}).');
    }
  }

  void _link(String code, String token) {
    _write('syncCode', code);
    _write('syncToken', token);
    _write('syncSeq', null);
    _rec.removeWhere((_, e) => e.v == null); // chuyện xoá của lần nối trước không áp sang mã này
    _dirty
      ..clear()
      ..addAll(_rec.keys); // gửi hết những gì máy này đang có để gộp
    _save();
  }

  /// Bỏ liên kết trên máy này; danh sách vẫn còn.
  void unlinkLocal() {
    for (final k in ['syncCode', 'syncToken', 'syncSeq']) {
      _write(k, null);
    }
    changed.value++;
  }

  Future<void> createCode() async {
    final r = await _call('mrt_create', const {});
    _link('${r['code']}', '${r['token']}');
    await sync();
  }

  Future<void> joinCode(String input) async {
    final c = input.replaceAll(RegExp(r'\D'), '');
    if (c.length != 12) throw const SyncError('Mã gồm đủ 12 số.');
    final r = await _call('mrt_join', {'p_code': c});
    _link(c, '${r['token']}');
    await sync();
  }

  /// Đổi mã: các máy khác bị thoát, phải nhập mã mới.
  Future<void> rotateCode() async {
    final r = await _call('mrt_rotate', {'p_token': _read('syncToken')});
    _write('syncCode', '${r['code']}');
    changed.value++;
  }

  Future<void> leave() async {
    final t = _read('syncToken');
    unlinkLocal();
    if (t != null) await _rpc('mrt_leave', {'p_token': t}).then((_) {}, onError: (_) {});
  }

  Future<void> syncQuietly() => sync().then((_) {}, onError: (_) {});

  /// Gửi thay đổi trên máy này và nhận thay đổi từ máy khác. Đang chạy thì chờ lượt đó rồi chạy tiếp.
  Future<void> sync() async {
    while (_running != null) {
      await _running!.then((_) {}, onError: (_) {});
    }
    if (!linked) return;
    final run = _running = _syncAll();
    try {
      await run;
      lastSync = DateTime.now();
      lastError = null;
      _fails = 0;
    } catch (e) {
      lastError = '$e';
      // Mất mạng: tự thử lại sau 15, 30, 60 giây (sau đó trang chủ vẫn thử 2 phút một lần).
      if (e is SyncError && e.network && retry.isNotEmpty && _fails < 3) {
        _later?.cancel();
        _later = Timer(Duration(seconds: 15 << _fails++), syncQuietly);
      }
      rethrow;
    } finally {
      _running = null;
      status.value++;
    }
  }

  /// Gửi lại cùng một thay đổi không sao cả (máy chủ so theo lúc sửa) → được phép thử lại.
  Future<Map<String, dynamic>> _callSync(Map<String, dynamic> args) async {
    for (var i = 0;; i++) {
      try {
        return await _call('mrt_sync', args);
      } on SyncError catch (e) {
        if (!e.network || i >= retry.length) rethrow;
        await Future<void>.delayed(Duration(seconds: retry[i]));
      }
    }
  }

  Future<void> _syncAll() async {
    var changedHere = false;
    do {
      final token = _read('syncToken');
      if (token == null) return;
      final sent = {for (final k in _dirty.take(200)) k: _rec[k]!};
      final r = await _callSync({
        'p_token': token,
        'p_since': int.tryParse(_read('syncSeq') ?? '') ?? 0,
        'p_changes': [for (final e in sent.entries) {'k': e.key, 'v': e.value.v, 't': e.value.t}],
      });
      if (_read('syncToken') != token) return; // vừa ngừng đồng bộ
      _skew = (r['now'] as num).toInt() - _clock();
      _write('libSkew', '$_skew');
      // Đã gửi xong, trừ bài vừa được sửa thêm trong lúc chờ mạng.
      sent.forEach((k, e) {
        if (_rec[k]!.t == e.t) _dirty.remove(k);
      });
      for (final row in r['rows'] as List) {
        final k = row['k'] as String;
        if (_dirty.contains(k)) continue; // bản sửa trên máy này mới hơn, lượt sau gửi
        final v = row['v'] as Map<String, dynamic>?;
        if (!mapEquals(_rec[k]?.v, v)) changedHere = true;
        _rec[k] = (v: v, t: (row['t'] as num).toInt());
      }
      _write('syncSeq', '${r['seq']}');
      _save();
    } while (_dirty.isNotEmpty);
    if (changedHere) changed.value++;
  }
}

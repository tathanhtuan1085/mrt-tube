import 'dart:convert';
import 'dart:io';

import 'package:adfree_tube/library.dart';
import 'package:adfree_tube/yt_search.dart';
import 'package:flutter_test/flutter_test.dart';

VideoItem vid(String id) => VideoItem(id: id, title: 'Bài $id', channel: 'c');

/// Máy chủ giả, cùng luật với hàm mrt_sync: t lớn hơn thắng.
class FakeServer {
  final rows = <String, Map<String, dynamic>>{};
  int seq = 0, now = 1000000;
  bool offline = false;
  Future<void> Function()? during;
  Future<Map<String, dynamic>> call(String fn, Map<String, dynamic> a) async {
    if (offline) throw const SocketException('x');
    if (fn == 'mrt_create') return {'code': '123456789012', 'token': 't'};
    if (fn == 'mrt_join') return a['p_code'] == '123456789012' ? {'token': 't'} : {'err': 'code'};
    if (fn == 'mrt_sync') {
      final ch = (jsonDecode(jsonEncode(a['p_changes'])) as List).cast<Map<String, dynamic>>();
      final keys = {for (final c in ch) c['k']};
      for (final c in ch) {
        final t = (c['t'] as int).clamp(0, now + 60000);
        seq++;
        if (rows[c['k']] == null || t > (rows[c['k']]!['t'] as int)) rows[c['k'] as String] = {'k': c['k'], 'v': c['v'], 't': t, 's': seq};
      }
      final out = rows.values.where((r) => (r['s'] as int) > (a['p_since'] as int) || keys.contains(r['k'])).toList();
      final res = jsonDecode(jsonEncode({'now': now, 'seq': seq, 'rows': out})) as Map<String, dynamic>;
      final d = during;
      during = null;
      await d?.call();
      return res;
    }
    return {};
  }
}

Library device(Map<String, String> disk, {Rpc? rpc, int Function()? clock, List<int> retry = const [], List<VideoItem> old = const []}) => Library(
    read: (k) => disk[k],
    write: (k, v) => v == null ? disk.remove(k) : disk[k] = v,
    rpc: rpc,
    clock: clock,
    retry: retry,
    oldFavorites: old);

List<String> ids(List<VideoItem> l) => [for (final v in l) v.id];

void main() {
  test('chuyển Yêu thích cũ, giữ thứ tự, còn nguyên sau khi mở lại', () {
    final d = <String, String>{};
    final a = device(d, old: [vid('b'), vid('a')]);
    expect(ids(a.favorites), ['b', 'a']);
    a.toggleFavorite(vid('c'));
    expect(ids(device(d).favorites), ['c', 'b', 'a']);
  });

  test('playlist: thêm, sắp xếp, đổi tên, xoá', () {
    final a = device({});
    final p = a.createPlaylist(' Đi đường ');
    for (final x in ['1', '2', '3', '2']) {
      a.addSong(p.id, vid(x));
    }
    expect(ids(a.songs(p.id)), ['1', '2', '3']);
    a.moveSong(p.id, 2, 0);
    expect(ids(a.songs(p.id)), ['3', '1', '2']);
    a.moveSong(p.id, 0, 1);
    expect(ids(a.songs(p.id)), ['1', '3', '2']);
    a.removeSong(p.id, '3');
    a.renamePlaylist(p.id, 'Xe');
    expect([ids(a.songs(p.id)), a.playlists.single.name], [['1', '2'], 'Xe']);
    a.deletePlaylist(p.id);
    expect([a.playlists, a.songs(p.id)], [isEmpty, isEmpty]);
  });

  test('hai máy gộp danh sách; xoá ở máy này thì máy kia mất; giờ máy sai vẫn đúng', () async {
    final s = FakeServer();
    final phone = device({}, rpc: s.call, clock: () => s.now, old: [vid('a')]);
    final car = device({}, rpc: s.call, clock: () => s.now + 99999999, old: [vid('b')]); // xe chạy nhanh giờ
    await phone.createCode();
    final p = phone.createPlaylist('Nhạc xe');
    phone.addSong(p.id, vid('x'));
    await phone.sync();
    await expectLater(car.joinCode('999999999999'), throwsA(isA<SyncError>()));
    await car.joinCode('1234 5678 9012');
    expect(ids(car.favorites).toSet(), {'a', 'b'});
    expect(ids(car.songs(car.playlists.single.id)), ['x']);
    s.now += 1000;
    car.renamePlaylist(p.id, 'Tên từ xe');
    await car.sync();
    await phone.sync();
    expect([phone.playlistName(p.id), ids(phone.favorites).toSet()], ['Tên từ xe', {'a', 'b'}]);
    s.now += 1000;
    phone.renamePlaylist(p.id, 'Tên từ điện thoại');
    phone.toggleFavorite(vid('b'));
    await phone.sync();
    await car.sync();
    expect([car.playlistName(p.id), ids(car.favorites)], ['Tên từ điện thoại', ['a']]);
  });

  test('mất mạng vẫn sửa, có mạng gửi; sửa trong lúc đang gửi không mất', () async {
    final s = FakeServer();
    final d = <String, String>{};
    var a = device(d, rpc: s.call, clock: () => s.now);
    await a.createCode();
    s.offline = true;
    a.toggleFavorite(vid('a'));
    await expectLater(a.sync(), throwsA(isA<SyncError>()));
    a = device(d, rpc: s.call, clock: () => s.now); // tắt mở lại app
    s.offline = false;
    s.during = () async => a.toggleFavorite(vid('a')); // bỏ thích đúng lúc đang gửi
    await a.sync();
    expect([a.isFavorite('a'), s.rows['f:a']!['v']], [false, null]);
  });

  test('mạng chập chờn: tự thử lại, hết lỗi thì xoá dòng báo lỗi', () async {
    final s = FakeServer();
    var fail = 0;
    final a = device({}, clock: () => s.now, retry: [0, 0], rpc: (fn, x) async {
      if (fn == 'mrt_sync' && fail-- > 0) throw const SocketException('x');
      return s.call(fn, x);
    });
    await a.createCode();
    a.toggleFavorite(vid('a'));
    fail = 2;
    await a.sync(); // hai lần đầu hỏng, lần ba được
    expect(s.rows.containsKey('f:a'), true);
    fail = 3;
    await expectLater(a.sync(), throwsA(isA<SyncError>()));
    expect(a.lastError, isNotNull);
    final seen = a.status.value;
    fail = 0;
    await a.sync();
    expect([a.lastError, a.status.value], [null, seen + 1]);
  });

  test('danh sách dài gửi nhiều đợt', () async {
    final s = FakeServer();
    final a = device({}, rpc: s.call, clock: () => s.now, old: [for (var i = 0; i < 450; i++) vid('v$i')]);
    await a.createCode();
    expect(s.rows.length, 450);
  });

  // Chạy thật với máy chủ: flutter test --dart-define=LIVE=1 test/library_test.dart
  test('máy chủ thật', () async {
    HttpOverrides.global = null;
    final a = device({}, old: [vid('a')]), b = device({}, old: [vid('b')]);
    await a.createCode();
    final p = a.createPlaylist('Thử tiếng Việt ❤');
    a.addSong(p.id, vid('x'));
    await a.sync();
    await expectLater(b.joinCode('000000000000'), throwsA(isA<SyncError>()));
    await b.joinCode(a.code!);
    expect([ids(b.favorites).toSet(), b.playlistName(p.id), ids(b.songs(p.id))], [{'a', 'b'}, 'Thử tiếng Việt ❤', ['x']]);
    b.deletePlaylist(p.id);
    b.toggleFavorite(vid('a'));
    await b.sync();
    await a.sync();
    expect([a.playlists, ids(a.favorites)], [isEmpty, ['b']]);
    final old = b.code!;
    await b.rotateCode();
    await expectLater(a.sync(), throwsA(isA<SyncError>())); // máy a bị thoát
    expect([a.linked, ids(a.favorites)], [false, ['b']]); // nhưng không mất bài
    await expectLater(a.joinCode(old), throwsA(isA<SyncError>()));
    await a.joinCode(b.code!);
    await a.leave();
    await b.leave();
  }, skip: const bool.hasEnvironment('LIVE') ? false : 'cần mạng');
}

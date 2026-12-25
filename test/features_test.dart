import 'package:adfree_tube/diag.dart';
import 'package:adfree_tube/eq.dart';
import 'package:adfree_tube/store.dart';
import 'package:adfree_tube/yt_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Nhật ký lỗi nhận ra lúc nhạc khựng', () {
    final t = DateTime(2026);
    Map s(double pos, {bool playing = true}) => {'pos': pos, 'playing': playing, 'q': 'large', 'vid': 'a', 'buf': 0};
    void at(int sec, double pos) => Diag.tick(s(pos), now: t.add(Duration(seconds: sec)));
    at(0, 0);
    at(1, 1);
    expect(Diag.lines, isEmpty);
    at(2, 1);
    at(3, 1);
    at(4, 2);
    expect(Diag.lines.length, 2);
    expect(Diag.lines[0], contains('KHỰNG'));
    expect(Diag.lines[1], contains('Chạy lại'));
  });

  group('Đoán thể loại', () {
    final cases = {
      'Liên Khúc Bolero Trữ Tình Hay Nhất 2024': Genre.bolero,
      'Nhạc Vàng Xưa Tuyển Chọn': Genre.bolero,
      'Karaoke Duyên Phận Tone Nam': Genre.karaoke,
      'NONSTOP Vinahouse 2024 - Nhạc Sàn Cực Mạnh': Genre.edm,
      'Hoa Nở Không Màu (Remix)': Genre.edm,
      'Nhạc Không Lời Piano Thư Giãn': Genre.instrumental,
      'Nhạc Sống Thôn Quê Mới Nhất': Genre.live,
      'Chúng Ta Của Hiện Tại - Sơn Tùng M-TP': Genre.pop,
      'Bài hát tình cảm nhẹ nhàng': Genre.pop, // "tình cảm" không phải "tình ca"
    };
    cases.forEach((title, g) => test(title, () => expect(Eq.detect(title), g)));

    test('theo nhóm khi tên bài không rõ', () {
      expect(Eq.detect('Duyên Phận', hint: Eq.fromGroup('NHẠC VÀNG')), Genre.bolero);
      expect(Eq.detect('Remix 2024', hint: Eq.fromGroup('NHẠC VÀNG')), Genre.edm);
    });

    test('bỏ dấu', () => expect(Eq.unaccent('nhạc sống thôn quê đẹp'), 'nhac song thon que dep'));
  });

  test('bộ lọc mpv', () {
    expect(Eq.mpvAf(Eq.flat), '');
    expect(Eq.gains(Genre.edm, 0), Eq.presets[Genre.edm]);
    expect(Eq.gains(Genre.edm, 2)[0], 10.5); // Mạnh: trầm +10.5 dB
    final af = Eq.mpvAf(Eq.gains(Genre.edm, 1));
    expect(af, startsWith('lavfi=[highpass=f=30,bass=g=7.0:f=120'));
    expect(af, contains('volume=-3.5dB'));
    final car = Eq.gains(Genre.edm, 2, car: true); // loa xe có sub: trầm gọn
    expect(car[0], 1.5);
    expect(car[1], -1.5);
  });

  group('Lưu trên máy', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Store.init();
    });

    test('nghe tiếp chỗ đang dừng', () {
      const dur = Duration(minutes: 5);
      Store.savePosition('a', const Duration(seconds: 95), dur);
      expect(Store.resumeAt('a'), const Duration(seconds: 95));
      Store.savePosition('a', const Duration(seconds: 290), dur); // gần hết bài
      expect(Store.resumeAt('a'), isNull);
      Store.savePosition('b', const Duration(seconds: 5), dur); // mới nghe vài giây
      expect(Store.resumeAt('b'), isNull);
      Store.savePosition('c', const Duration(seconds: 30), const Duration(seconds: 60)); // bài quá ngắn
      expect(Store.resumeAt('c'), isNull);
    });

    test('yêu thích', () {
      final v = VideoItem(id: 'x1', title: 'Bài 1', channel: 'C');
      expect(Store.toggleFavorite(v), isTrue);
      expect(Store.isFavorite('x1'), isTrue);
      expect(Store.favorites.single.title, 'Bài 1');
      expect(Store.toggleFavorite(v), isFalse);
      expect(Store.favorites, isEmpty);
    });
  });
}

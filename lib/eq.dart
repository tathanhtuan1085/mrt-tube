// Tự chỉnh âm (equalizer) theo thể loại nhạc, đoán từ tên bài hoặc nhóm nhạc đang mở.
// Chế độ HD: Web Audio trong trang YouTube. Chế độ Gốc: bộ lọc âm thanh của mpv.

enum Genre { pop, bolero, instrumental, karaoke, edm, live }

class Eq {
  /// Tần số các dải (Hz): trầm, trầm-trung, trung, trung-cao (giọng hát), cao.
  /// Dải trầm đặt ở 120 Hz để loa điện thoại cũng nghe được (loa nhỏ gần như không phát 80 Hz).
  static const bands = [120, 400, 1500, 3500, 10000];

  /// Mức cơ bản; nhân với hệ số của mức Nhẹ / Vừa / Mạnh.
  static const presets = <Genre, List<double>>{
    Genre.pop: [3, 1, -1, 1.5, 2],
    Genre.bolero: [2, 1.5, -0.5, 2, 1], // ấm, rõ giọng ca
    Genre.instrumental: [1.5, 0, -0.5, 1, 2.5], // trong, sáng (piano, guitar, sáo)
    Genre.karaoke: [3, 1, 0, 1.5, 1.5],
    Genre.edm: [4, 1.5, -1.5, 0.5, 2], // trầm mạnh cho nhạc sàn, remix
    Genre.live: [3.5, 1.5, -0.5, 1.5, 1.5], // nhạc sống: organ, trống
  };

  static const levelNames = ['Nhẹ', 'Vừa', 'Mạnh'];
  static const _mult = [1.0, 1.8, 2.6];

  /// Mức tăng/giảm (dB) của thể loại [g] ở mức [level] (0 Nhẹ, 1 Vừa, 2 Mạnh).
  ///
  /// [car]: loa ngoài có loa trầm (sub) như loa ô tô: sub đã đủ trầm, tăng thêm sẽ ù, bụp.
  /// Khi đó gần như không tăng trầm, giảm dải 400 Hz (tiếng ù trong xe) cho gọn, rõ giọng.
  static List<double> gains(Genre g, int level, {bool car = false}) {
    final m = _mult[level.clamp(0, 2)];
    final r = [for (final x in presets[g]!) (x * m * 2).round() / 2];
    if (car) {
      r[0] = ((r[0] * 0.25).clamp(0, 1.5) * 2).round() / 2;
      r[1] = -1.5;
    }
    return r;
  }

  static const names = <Genre, String>{
    Genre.pop: 'Nhạc trẻ',
    Genre.bolero: 'Bolero',
    Genre.instrumental: 'Không lời',
    Genre.karaoke: 'Karaoke',
    Genre.edm: 'Nhạc sàn',
    Genre.live: 'Nhạc sống',
  };

  static const flat = [0.0, 0.0, 0.0, 0.0, 0.0];

  /// Nhóm trên trang chủ → thể loại.
  static Genre? fromGroup(String? group) => switch (group) {
    'NHẠC VÀNG' => Genre.bolero,
    'NHẠC KHÔNG LỜI' => Genre.instrumental,
    'KARAOKE' => Genre.karaoke,
    'NHẠC SÀN' => Genre.edm,
    'NHẠC SỐNG' => Genre.live,
    'NHẠC HOT' || 'NHẠC AI' => Genre.pop,
    _ => null,
  };

  static const _keys = <Genre, List<String>>{
    Genre.karaoke: ['karaoke', 'beat chuan', 'tone nam', 'tone nu'],
    Genre.edm: ['remix', 'edm', 'nhac san', 'vinahouse', 'house', 'nonstop', 'bass boosted', 'dj'],
    Genre.instrumental: ['khong loi', 'instrumental', 'piano', 'guitar', 'hoa tau', 'sao truc', 'thu gian', 'relax', 'lofi', 'lo fi'],
    Genre.live: ['nhac song', 'thon que', 'organ'],
    Genre.bolero: ['bolero', 'nhac vang', 'tru tinh', 'nhac xua', 'tinh ca', 'que huong', 'song ca', 'cai luong'],
  };

  /// Đoán thể loại từ tên bài; không đoán được thì theo nhóm đang mở, mặc định nhạc trẻ.
  static Genre detect(String title, {Genre? hint}) {
    // So khớp theo cả từ ("tình ca" khác "tình cảm").
    final t = ' ${unaccent(title.toLowerCase()).replaceAll(RegExp(r'[^a-z0-9]+'), ' ')} ';
    for (final e in _keys.entries) {
      if (e.value.any((k) => t.contains(' $k '))) return e.key;
    }
    return hint ?? Genre.pop;
  }

  /// Lệnh JS cho trang YouTube (chế độ HD).
  static String js(List<double> g) => 'window.__mrtEq && __mrtEq([${g.join(',')}])';

  /// Bộ lọc mpv (chế độ Gốc). Giảm âm lượng chung theo mức tăng lớn nhất để không bị rè.
  static String mpvAf(List<double> g) {
    if (g.every((x) => x == 0)) return '';
    final pre = -(g.reduce((a, b) => a > b ? a : b) * 0.5);
    final f = [
      'highpass=f=30', // bỏ phần siêu trầm loa không phát được, chỉ gây ù / bụp
      'bass=g=${g[0]}:f=${bands[0]}',
      for (var i = 1; i < 4; i++) 'equalizer=f=${bands[i]}:t=o:w=1.2:g=${g[i]}',
      'treble=g=${g[4]}:f=${bands[4]}',
      'volume=${pre.toStringAsFixed(1)}dB',
    ];
    return 'lavfi=[${f.join(',')}]';
  }

  static const _from = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
  static const _to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

  /// Bỏ dấu tiếng Việt (chữ thường).
  static String unaccent(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      final c = String.fromCharCode(r);
      final i = _from.indexOf(c);
      b.write(i < 0 ? c : _to[i]);
    }
    return b.toString();
  }
}

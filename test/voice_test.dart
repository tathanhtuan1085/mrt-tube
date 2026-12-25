import 'package:adfree_tube/voice.dart';
import 'package:adfree_tube/voice_fix.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chữ kết thúc OK / GO', () {
    for (final w in ['OK', 'ok', 'Okay', 'oke', 'ô kê', 'Ô Kê', 'O.K.', 'GO', 'go.', 'gô']) {
      expect(Voice.stripEndWord('duyên phận $w'), 'duyên phận', reason: w);
    }
    for (final s in ['duyên phận', 'ok', 'GO', 'gò công', 'ok em ơi', 'bài hát lego', 'xin chào book', 'ngô', 'con ngô']) {
      expect(Voice.stripEndWord(s), null, reason: s);
    }
  });
  test('chữ kết thúc TÌM / OK / GO', () {
    expect(Voice.stripEndWord('Sơn Tùng tìm'), 'Sơn Tùng');
    expect(Voice.stripEndWord('lạc trôi tìm đi'), 'lạc trôi');
    expect(Voice.stripEndWord('hãy trao cho anh ok'), 'hãy trao cho anh');
    expect(Voice.stripEndWord('bolero go'), 'bolero');
    expect(Voice.stripEndWord('trái tim'), null);
    expect(Voice.stripEndWord('tìm'), null);
  });
  test('làm sạch câu nói', () {
    expect(Voice.clean('ừm tìm bài hát của Mỹ Tâm'), 'Mỹ Tâm');
    expect(Voice.clean('cho tôi nghe bài lạc trôi'), 'lạc trôi');
    expect(Voice.clean('Tìm lại bầu trời'), 'Tìm lại bầu trời');
    expect(Voice.clean('Nghe như tình yêu'), 'Nghe như tình yêu');
    expect(Voice.clean('Người ấy'), 'Người ấy');
    expect(Voice.clean('nhạc bô lê rô rì mix'), 'nhạc bolero remix');
    expect(Voice.clean('ca ra ô kê ơ'), 'karaoke');
    expect(Voice.clean('à'), '');
  });
  test('không bỏ nhầm chữ trong tên bài', () {
    expect(Voice.clean('À ơi mẹ ru con'), 'À ơi mẹ ru con');
    expect(Voice.clean('mưa ơ kìa'), 'mưa ơ kìa');
  });
  test('sửa chữ đồng âm theo gợi ý YouTube', () {
    String fix(String s, List<String> g) => VoiceFix.pick([s], [g]);
    expect(fix('lạc chôi', ['lạc trôi', 'lạc trôi karaoke']), 'lạc trôi');
    expect(fix('nạc trôi remix', ['lạc trôi remix']), 'lạc trôi remix');
    expect(fix('dừng lá thấp', ['rừng lá thấp']), 'rừng lá thấp');
    expect(fix('lỗi buồn hoa phượng', ['nỗi buồn hoa phượng']), 'nỗi buồn hoa phượng');
    expect(fix('giọt lệ đài chang', ['giọt lệ đài trang']), 'giọt lệ đài trang');
    expect(fix('duyên phần', ['duyên phận', 'duyên phần lan']), 'duyên phận');
    // Đúng sẵn, hoặc gợi ý đọc khác hẳn → giữ nguyên lời người nói.
    expect(fix('Đan Nguyên', ['đan nguyên', 'đan nguyên karaoke']), 'Đan Nguyên');
    expect(fix('đen vầu', ['đền bầu']), 'đen vầu');
    expect(fix('bài của tôi', []), 'bài của tôi');
    // Cách nghe thứ hai mới là tên bài có thật.
    expect(VoiceFix.pick(['mỹ tân', 'mỹ tâm'], [[], ['mỹ tâm']]), 'mỹ tâm');
  });
  test('chữ TÌM bị nghe nhầm', () {
    expect(Voice.stripEndWord('ca sĩ khánh phương dìm'), 'ca sĩ khánh phương');
    expect(VoiceFix.pick(['khánh phương tim', 'khánh phương'], [[], ['khánh phương']]), 'khánh phương');
    expect(VoiceFix.pick(['trái tim', 'trái'], [['trái tim'], ['trái']]), 'trái tim');
  });
}

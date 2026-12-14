import 'package:adfree_tube/voice.dart';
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
}

import 'package:adfree_tube/voice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
}

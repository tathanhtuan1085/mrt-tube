import 'package:adfree_tube/updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('so sánh phiên bản', () {
    expect(Updater.isNewer('v1.2.0', '1.1.0'), isTrue);
    expect(Updater.isNewer('1.1.10', '1.1.9'), isTrue);
    expect(Updater.isNewer('v1.1.0', '1.1.0'), isFalse);
    expect(Updater.isNewer('1.0.9', '1.1.0'), isFalse);
    expect(Updater.isNewer('2', '1.9.9'), isTrue);
  });
}

// Chạy trên Android TV: nhận biết máy và các bộ giải mã hình bằng phần cứng.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class Tv {
  static bool on = false;

  /// Bấm nút micro / kính lúp trên remote.
  static final mic = StreamController<void>.broadcast();

  /// Từ khoá do Google Assistant của TV gửi sang ("tìm … trên MrT Tube").
  static final query = StreamController<String>.broadcast();
  static String? pendingQuery; // tới lúc trang chủ chưa mở
  static void onQuery(String q) {
    q = q.trim();
    if (q.isEmpty) return;
    query.hasListener ? query.add(q) : pendingQuery = q;
  }

  /// Chuẩn hình TV KHÔNG giải mã được bằng phần cứng (av01 / vp9). Báo cho YouTube biết để nó gửi
  /// chuẩn khác; nếu không, CPU của TV phải tự giải mã → giật, tụt hình.
  static List<String> noCodec = const [];

  /// Mức hình cao nhất TV này chạy mượt, đo được lúc phát ('' = chưa thấy bị yếu).
  static String cap = '';

  /// Lúc app vừa mở, phía Android có thể chưa sẵn sàng → hỏi lại vài lần.
  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    for (var i = 0; i < 25; i++) {
      try {
        final m = await const MethodChannel('mrt/focus').invokeMapMethod<String, dynamic>('tv');
        on = m?['tv'] == true;
        // Remote: luôn hiện khung sáng ở mục đang chọn (mặc định Flutter tưởng là máy cảm ứng).
        if (on) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
        noCodec = [...?(m?['noCodec'] as List?)?.cast<String>()];
        onQuery('${m?['query'] ?? ''}');
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }
}

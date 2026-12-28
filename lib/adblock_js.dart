// Script chạy trong trang YouTube (WebView) trước mọi script của trang.
//
// 3 lớp:
//  1. Cắt dữ liệu quảng cáo (adPlacements, playerAds, adSlots…) khỏi phản hồi JSON
//     của YouTube → trình phát không biết có quảng cáo để chèn.
//  2. Nếu quảng cáo vẫn lọt: tắt tiếng, tua tới cuối, bấm "Bỏ qua".
//  3. Ẩn khung quảng cáo / banner / hộp thoại "trình chặn quảng cáo".
const adBlockJs = r'''
(function () {
  if (window.__adfree) return;
  window.__adfree = true;

  var AD_KEYS = ['adPlacements', 'adSlots', 'playerAds', 'adBreakHeartbeatParams',
                 'adSignalsInfo', 'adInferredBlockingStatus'];

  function prune(o) {
    try {
      if (!o || typeof o !== 'object') return o;
      for (var i = 0; i < AD_KEYS.length; i++) {
        if (AD_KEYS[i] in o) delete o[AD_KEYS[i]];
      }
      if (o.playerResponse) prune(o.playerResponse);
      if (Array.isArray(o)) for (var j = 0; j < o.length; j++) if (o[j] && o[j].playerResponse) prune(o[j].playerResponse);
      if (o.auxiliaryUi && o.auxiliaryUi.messageRenderers &&
          o.auxiliaryUi.messageRenderers.enforcementMessageViewModel) {
        delete o.auxiliaryUi.messageRenderers.enforcementMessageViewModel;
      }
    } catch (e) {}
    return o;
  }

  // 1a. JSON.parse
  var origParse = JSON.parse;
  JSON.parse = function () { return prune(origParse.apply(this, arguments)); };

  // 1b. fetch(...).json()
  if (window.Response && Response.prototype.json) {
    var origJson = Response.prototype.json;
    Response.prototype.json = function () { return origJson.apply(this, arguments).then(prune); };
  }

  // 1c. Biến khởi tạo trong trang
  ['ytInitialPlayerResponse', 'ytInitialData'].forEach(function (name) {
    var val;
    try {
      Object.defineProperty(window, name, {
        configurable: true,
        get: function () { return val; },
        set: function (v) { val = prune(v); }
      });
    } catch (e) {}
  });

  // 3. CSS ẩn quảng cáo
  var css = [
    '#masthead-ad', '#player-ads', '.ytp-ad-overlay-container', '.ytp-ad-message-container',
    'ytd-ad-slot-renderer', 'ytd-in-feed-ad-layout-renderer', 'ytd-banner-promo-renderer',
    'ytd-promoted-sparkles-web-renderer', 'ytd-display-ad-renderer', 'ytd-promoted-video-renderer',
    'ytd-companion-slot-renderer', 'ytd-action-companion-ad-renderer', 'ytd-merch-shelf-renderer',
    'ytd-statement-banner-renderer', 'ytd-enforcement-message-view-model',
    'ad-slot-renderer', 'ytm-companion-ad-renderer', 'ytm-promoted-sparkles-web-renderer',
    'ytm-promoted-video-renderer', 'ytm-companion-slot', 'ytm-ad-slot-renderer',
    '.ytd-player-legacy-desktop-watch-ads-renderer', 'ytd-rich-item-renderer:has(ytd-ad-slot-renderer)',
    'tp-yt-paper-dialog:has(ytd-enforcement-message-view-model)'
  ].join(',') + '{display:none!important}';
  function addCss() {
    if (document.getElementById('__adfree_css')) return;
    var s = document.createElement('style');
    s.id = '__adfree_css';
    s.textContent = css;
    (document.head || document.documentElement).appendChild(s);
  }

  // 2. Tua / bỏ qua quảng cáo lọt lưới
  var wasMuted = null;
  function tick() {
    addCss();
    var player = document.querySelector('.html5-video-player, #movie_player');
    var video = document.querySelector('video');
    var inAd = player && (player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting'));
    if (video && inAd) {
      if (wasMuted === null) wasMuted = video.muted;
      video.muted = true;
      try { video.playbackRate = 16; } catch (e) {}
      if (isFinite(video.duration) && video.duration > 0) video.currentTime = video.duration;
      var skip = document.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-ad-skip-button-slot button, .videoAdUiSkipButton');
      if (skip) skip.click();
    } else if (video && wasMuted !== null) {
      video.muted = wasMuted;
      wasMuted = null;
      if (video.playbackRate > 2) video.playbackRate = 1;
    }
    // Hộp thoại chống chặn quảng cáo
    var enf = document.querySelector('ytd-enforcement-message-view-model');
    if (enf) {
      var dlg = enf.closest('tp-yt-paper-dialog');
      (dlg || enf).remove();
      var bd = document.querySelector('tp-yt-iron-overlay-backdrop');
      if (bd) bd.remove();
      if (video && video.paused) video.play();
    }
  }
  setInterval(tick, 500);
  document.addEventListener('DOMContentLoaded', tick);
})();
''';

// Phát nền: YouTube tự dừng video khi trang bị ẩn (app xuống nền / tắt màn hình) hoặc khi
// app khác giành âm thanh (chỉ đường, âm xi-nhan, thông báo). Script này:
//  - luôn báo trang "đang hiển thị";
//  - nếu video bị dừng mà người dùng không bấm dừng → tự phát tiếp;
//  - gửi trạng thái phát về app để hiện trên thông báo / màn hình khoá.
const backgroundJs = r'''
(function () {
  if (window.__adfreeBg) return;
  window.__adfreeBg = true;
  try {
    Object.defineProperty(document, 'hidden', { get: function () { return false; } });
    Object.defineProperty(document, 'visibilityState', { get: function () { return 'visible'; } });
    Object.defineProperty(document, 'webkitVisibilityState', { get: function () { return 'visible'; } });
    Object.defineProperty(document, 'hasFocus', { value: function () { return true; } });
  } catch (e) {}
  ['visibilitychange', 'webkitvisibilitychange', 'pagehide', 'blur'].forEach(function (t) {
    window.addEventListener(t, function (e) { e.stopImmediatePropagation(); }, true);
    document.addEventListener(t, function (e) { e.stopImmediatePropagation(); }, true);
  });

  var userPaused = false, lastUser = 0, lastBack = 0;
  // Mở bài không tự phát: giữ dừng tới khi người dùng bấm Play.
  var hold = !!window.__mrtNoAuto;
  // Chỉ tính thao tác thật của người dùng (bỏ qua các click do script tự bấm: nút bật tiếng, bỏ qua QC).
  function markUser(e) { if (e && e.isTrusted) lastUser = Date.now(); }
  ['pointerdown', 'touchstart', 'keydown', 'click'].forEach(function (t) {
    document.addEventListener(t, markUser, true);
  });
  window.__adfreePlay = function () { hold = false; userPaused = false; var v = document.querySelector('video'); if (v) v.play(); };
  window.__adfreePause = function () { userPaused = true; var v = document.querySelector('video'); if (v) v.pause(); };
  window.__adfreeSeek = function (s) { var v = document.querySelector('video'); if (v) v.currentTime = s; };

  var hooked = null;
  setInterval(function () {
    var v = document.querySelector('video');
    if (!v) return;
    if (hooked !== v) {
      hooked = v;
      v.__autoUnmute = true;
      v.addEventListener('volumechange', function () {
        if (Date.now() - lastUser < 1500) v.__autoUnmute = false; // người dùng tự tắt tiếng
      });
      v.addEventListener('pause', function () {
        if (Date.now() - lastUser < 1500) userPaused = true;
        // Bị hệ thống dừng (tiếng xi nhan, thông báo) → phát lại ngay, không đợi vòng kiểm tra 1 giây.
        if (userPaused || hold || v.ended || v.seeking) return;
        window.__mrtCut = (window.__mrtCut || 0) + 1; // số lần bị dừng ngoài ý muốn (chẩn đoán)
        if (Date.now() - lastBack < 400) return;
        lastBack = Date.now();
        setTimeout(function () {
          if (!v.paused || userPaused || hold || v.ended || document.querySelector('.ad-showing')) return;
          var p = v.play();
          if (p && p.catch) p.catch(function () {});
        }, 30);
      });
      v.addEventListener('waiting', function () { window.__mrtWaiting = (window.__mrtWaiting || 0) + 1; v.__w = v.__w || Date.now(); });
      // Tổng thời gian đứng chờ tải (chẩn đoán).
      v.addEventListener('playing', function () { if (v.__w) { window.__mrtStall = (window.__mrtStall || 0) + Date.now() - v.__w; v.__w = 0; } });
      v.addEventListener('play', function () {
        // Mở bài không tự phát: dừng đúng MỘT lần lúc YouTube tự phát, sau đó coi như người
        // dùng đã bấm dừng (không giành giật phát/dừng với YouTube → không giật tiếng).
        if (hold && Date.now() - lastUser >= 1500 && !document.querySelector('.ad-showing')) {
          hold = false;
          userPaused = true;
          v.pause();
          return;
        }
        hold = false;
        userPaused = false;
      });
    }
    var ad = document.querySelector('.ad-showing');
    // YouTube di động tự phát ở chế độ tắt tiếng → bật tiếng lại.
    if (!ad && v.muted && v.__autoUnmute && !v.paused) {
      v.muted = false;
      var ub = document.querySelector('.ytp-unmute, .ytmVideoInfoUnmuteButton, button[aria-label*="nmute"], button[aria-label*="Bật tiếng"]');
      if (ub) ub.click();
    }
    if (hold && !ad && !v.paused) {
      hold = false;
      userPaused = true;
      v.pause();
    } else if (v.paused && !v.ended && !userPaused && !ad && v.readyState > 1) {
      var p = v.play();
      if (p && p.catch) p.catch(function () {});
    }
    try {
      window.flutter_inappwebview.callHandler('state', {
        playing: !v.paused, pos: v.currentTime || 0, dur: isFinite(v.duration) ? v.duration : 0,
        ended: !!v.ended && !ad, ad: !!ad, rs: v.readyState, ns: v.networkState,
        buf: (function () { // số giây đã tải sẵn phía trước
          for (var i = 0; i < v.buffered.length; i++)
            if (v.buffered.start(i) <= v.currentTime + 0.5 && v.buffered.end(i) >= v.currentTime)
              return Math.round(v.buffered.end(i) - v.currentTime);
          return 0;
        })(),
        wt: window.__mrtWaiting || 0, st: window.__mrtStall || 0, cut: window.__mrtCut || 0,
        dr: (v.getVideoPlaybackQuality ? v.getVideoPlaybackQuality().droppedVideoFrames : -1),
        eq: window.__mrtEqState ? window.__mrtEqState() : '',
        cap: window.__mrtCap || '',
        kick: window.__mrtKick || 0,
        q: window.__mrtQualityNow ? window.__mrtQualityNow() : '',
        vid: (location.href.match(/[?&]v=([A-Za-z0-9_-]{11})/) || [])[1] || '',
        title: (document.title || '').replace(/ - YouTube$/, '')
      });
    } catch (e) {}
  }, 1000);
})();
''';

/// Phóng trình phát YouTube kín khung WebView (ẩn phần trang còn lại) để app tự hiện
/// thông tin + danh sách gợi ý bên cạnh.
const fillPlayerJs = r'''
(function () {
  var css = '#movie_player,.html5-video-player{position:fixed!important;left:0!important;top:0!important;' +
    'width:var(--mrtw,100vw)!important;height:var(--mrth,100vh)!important;max-height:none!important;z-index:2147483000!important;background:#000!important}' +
    'html,body{overflow:hidden!important;background:#000!important}' +
    'ytm-mobile-topbar-renderer,#masthead-container,header.mobile-topbar-header,.ghost-header,#header-bar,' +
    '.ytp-fullscreen-button,.fullscreen-icon,button[aria-label*="ull screen"],button[aria-label*="oàn màn hình"]{display:none!important}';
  function add() {
    if (document.getElementById('__mrtfill')) return;
    var st = document.createElement('style');
    st.id = '__mrtfill';
    st.textContent = css;
    (document.head || document.documentElement).appendChild(st);
  }
  add();
  document.addEventListener('DOMContentLoaded', add);
  // Khung trình phát (px) bên trong trang: trang luôn chiếm cả màn hình (YouTube chạy mượt như khi
  // toàn màn hình), chỉ video hiện ở phần trên; 0 = phủ hết.
  window.__mrtBox = function (w, h) {
    var r = document.documentElement.style;
    if (w > 0 && h > 0) { r.setProperty('--mrtw', w + 'px'); r.setProperty('--mrth', h + 'px'); }
    else { r.removeProperty('--mrtw'); r.removeProperty('--mrth'); }
    window.dispatchEvent(new Event('resize'));
  };
  // Phím remote TV / bàn phím bấm khi trình phát đang giữ focus → báo cho app (thoát toàn màn hình,
  // trả focus về danh sách). Không đụng phím phát/tạm dừng.
  document.addEventListener('keydown', function (e) {
    if (!e.isTrusted) return;
    if (/^(Arrow(Up|Down|Left|Right)|Enter|Escape)$/.test(e.key)) {
      if (!(e.repeat && e.key === 'Enter'))
        try { window.flutter_inappwebview.callHandler('key', e.key); } catch (x) {}
      e.preventDefault();
      e.stopPropagation();
    }
  }, true);
  // Tiết kiệm pin: giới hạn chất lượng hình (giải mã video + tải mạng là phần tốn pin nhất).
  // 'tiny' = 144p (chỉ nghe / tắt màn hình), 'large' = 480p (điện thoại), 'auto' = để YouTube tự chọn.
  var Q = ['tiny', 'small', 'medium', 'large', 'hd720', 'hd1080', 'hd1440', 'hd2160', 'highres'];
  var qWant = 'auto', qDone = '', qAt = 0, qTry = 0, qKey = '';
  function applyQuality() {
    try {
      var mp = document.getElementById('movie_player');
      var vid = (location.href.match(/[?&]v=([A-Za-z0-9_-]{11})/) || [])[1] || '';
      if (!mp || !vid || !mp.getAvailableQualityLevels || document.querySelector('.ad-showing')) return;
      var key = vid + ':' + qWant;
      if (qDone === key || Date.now() - qAt < 4000) return;
      var av = mp.getAvailableQualityLevels() || [];
      if (!av.length) return;
      qAt = Date.now();
      if (qKey !== key) { qKey = key; qTry = 0; }
      if (qWant === 'auto') {
        if (mp.setPlaybackQualityRange) mp.setPlaybackQualityRange('auto', 'auto');
        qDone = key;
        return;
      }
      var lim = Q.indexOf(qWant), pick = null;
      av.forEach(function (x) { var i = Q.indexOf(x); if (i >= 0 && i <= lim && (pick === null || i > Q.indexOf(pick))) pick = x; });
      if (!pick) pick = av[av.length - 1];
      if (mp.setPlaybackQualityRange) mp.setPlaybackQualityRange(pick, pick);
      if (mp.setPlaybackQuality) mp.setPlaybackQuality(pick);
      // Mạng yếu: YouTube không lên được mức muốn → thử 3 lần rồi thôi, ép mãi sẽ khựng tiếng.
      if (++qTry >= 3 || !mp.getPlaybackQuality || mp.getPlaybackQuality() === pick) qDone = key;
    } catch (x) {}
  }
  window.__mrtQuality = function (q) { tvAuto = q === 'auto'; if (tvAuto && window.__mrtTv) q = LAD[lvl]; if (q !== qWant) { qWant = q; qAt = 0; } applyQuality(); };
  window.__mrtQualityNow = function () { try { return document.getElementById('movie_player').getPlaybackQuality(); } catch (x) { return ''; } };
  // TV, "Tự động": để trang di động của YouTube tự chọn thì nó chỉ cho 360–480p. Ở đây lên thẳng
  // 1080p rồi hạ từng nấc khi mạng nghẽn (đứng chờ 2 lần / phút) hoặc TV rớt khung hình liên tục.
  // Mạng ổn lại 5 phút thì thử lên một nấc; hạ do TV yếu thì giữ luôn (__mrtCap, app nhớ cho bài sau).
  var LAD = ['hd1080', 'hd720', 'large', 'medium'];
  var tvAuto = !!window.__mrtTv, lvl = Math.max(0, LAD.indexOf(window.__mrtCap || ''));
  var dv = null, dd = 0, dt = 0, bad = 0, stalls = [], inStall = false, weak = 0, calm = Date.now(), quiet = 0;
  function step(to) {
    lvl = to; stalls = []; bad = weak = 0; calm = Date.now();
    quiet = Date.now() + 8000; // vừa đổi mức: YouTube tải lại, chưa tính là nghẽn
    qWant = LAD[lvl]; qAt = 0;
    applyQuality();
  }
  function watchTv() {
    if (!tvAuto || !window.__mrtTv) return;
    var v = document.querySelector('video'), now = Date.now();
    if (!v || document.querySelector('.ad-showing')) return;
    if (dv !== v) { dv = v; dd = dt = bad = 0; quiet = now + 10000; v.addEventListener('seeking', function () { quiet = Date.now() + 6000; }); }
    if (v.paused || v.ended) { inStall = false; quiet = Math.max(quiet, now + 3000); return; }
    var st = v.readyState < 3;
    if (now > quiet && st && !inStall) {
      stalls = stalls.filter(function (t) { return now - t < 60000; });
      stalls.push(now); calm = now;
      // Đã tải sẵn mà vẫn đứng = TV giải mã không kịp, không phải do mạng.
      for (var i = 0; i < v.buffered.length; i++)
        if (v.buffered.start(i) <= v.currentTime && v.buffered.end(i) > v.currentTime + 3) weak++;
    }
    inStall = st;
    if (stalls.length >= 2 && lvl < LAD.length - 1) {
      if (weak < 2) return step(lvl + 1); // do mạng
      // Do TV: chỉ hạ tới 720p; thấp hơn nữa phải đợi thấy rớt khung hình thật (bên dưới).
      if (lvl === 0) { window.__mrtCap = LAD[1]; return step(1); }
      stalls = []; weak = 0;
    }
    var cap = Math.max(0, LAD.indexOf(window.__mrtCap || ''));
    if (lvl > cap && now - calm > 300000) return step(lvl - 1);
    if (!v.getVideoPlaybackQuality) return;
    var q = v.getVideoPlaybackQuality(), d = q.droppedVideoFrames, t = q.totalVideoFrames;
    if (t < dt || now < quiet) { dd = d; dt = t; bad = 0; return; }
    if (t - dt < 120) return;
    bad = (d - dd) / (t - dt) > 0.2 ? bad + 1 : 0;
    dd = d; dt = t;
    if (bad >= 3 && lvl < 2) { window.__mrtCap = LAD[lvl + 1]; step(lvl + 1); }
  }
  // TV: YouTube thỉnh thoảng kẹt lúc nạp bài (đang phát mà 15 giây không tải được gì) → nạp lại đúng
  // chỗ đang nghe, tối đa 2 lần mỗi bài.
  var stuck = 0, kickVid = '', kicks = 0;
  function unstick() {
    if (!window.__mrtTv) return;
    var v = document.querySelector('video'), mp = document.getElementById('movie_player');
    var vid = (location.href.match(/[?&]v=([A-Za-z0-9_-]{11})/) || [])[1] || '';
    if (vid !== kickVid) { kickVid = vid; kicks = stuck = 0; }
    var ok = !v || !vid || !mp || !mp.loadVideoById || v.paused || v.ended || v.readyState >= 3 ||
      navigator.onLine === false || document.querySelector('.ad-showing');
    for (var i = 0; !ok && i < v.buffered.length; i++)
      if (v.buffered.start(i) <= v.currentTime + 0.5 && v.buffered.end(i) > v.currentTime + 1) ok = true;
    stuck = ok ? 0 : stuck + 1;
    if (stuck < 15 || kicks >= 2) return;
    stuck = 0; kicks++;
    window.__mrtKick = (window.__mrtKick || 0) + 1;
    qDone = ''; qAt = 0;
    try { mp.loadVideoById(vid, v.currentTime || 0); } catch (x) {}
  }
  var last = '';
  setInterval(function () {
    add();
    watchTv();
    unstick();
    var size = innerWidth + 'x' + innerHeight;
    if (size !== last) { last = size; window.dispatchEvent(new Event('resize')); }
    applyQuality();
  }, 1000);
})();
''';

/// TV: nói thật với YouTube là máy không giải mã được [no] bằng phần cứng → nó gửi chuẩn khác.
String tvCodecJs(List<String> no, String cap) => '''
(function () {
  window.__mrtTv = true;
  window.__mrtCap = '$cap';
  var no = [${no.map((c) => "'$c'").join(',')}];
  if (!no.length) return;
  function bad(t) { t = String(t || ''); return no.some(function (c) { return t.indexOf(c) >= 0; }); }
  [window.MediaSource, window.ManagedMediaSource].forEach(function (M) {
    if (!M || !M.isTypeSupported) return;
    var o = M.isTypeSupported.bind(M);
    M.isTypeSupported = function (t) { return !bad(t) && o(t); };
  });
  var can = HTMLMediaElement.prototype.canPlayType;
  HTMLMediaElement.prototype.canPlayType = function (t) { return bad(t) ? '' : can.call(this, t); };
  var mc = navigator.mediaCapabilities;
  if (mc && mc.decodingInfo) {
    var od = mc.decodingInfo.bind(mc);
    mc.decodingInfo = function (c) {
      if (c && c.video && bad(c.video.contentType))
        return Promise.resolve({ supported: false, smooth: false, powerEfficient: false, configuration: c });
      return od(c);
    };
  }
})();
''';

/// Tự chỉnh âm (EQ) bằng Web Audio. An toàn: chỉ nối âm thanh của video qua bộ lọc khi
/// AudioContext đang chạy và video phát bằng MediaSource (blob:) — nếu không thì để nguyên.
const eqJs = r'''
(function () {
  if (window.__mrtEqInit) return;
  window.__mrtEqInit = true;
  var AC = window.AudioContext || window.webkitAudioContext;
  var F = [120, 400, 1500, 3500, 10000];
  var ctx = null, el = null, pre = null, lim = null, filters = [], want = null;
  function build(v) {
    if (!ctx) ctx = new AC();
    if (ctx.state !== 'running') { ctx.resume().catch(function () {}); return; }
    if (el === v) return;
    if (!/^blob:/.test(v.currentSrc || v.src || '')) return;
    var src = ctx.createMediaElementSource(v);
    el = v;
    pre = ctx.createGain();
    filters = F.map(function (f, i) {
      var b = ctx.createBiquadFilter();
      b.type = i === 0 ? 'lowshelf' : i === F.length - 1 ? 'highshelf' : 'peaking';
      b.frequency.value = f;
      b.Q.value = i === 0 || i === F.length - 1 ? 0.7 : 0.9;
      return b;
    });
    // Bộ chặn đỉnh: tăng mạnh mà không bị rè / vỡ tiếng.
    lim = ctx.createDynamicsCompressor();
    // Chặn mềm, nhả chậm: tránh tiếng "phập phồng" theo nhịp trống khi trầm mạnh.
    lim.threshold.value = -1.5; lim.knee.value = 6; lim.ratio.value = 12;
    lim.attack.value = 0.005; lim.release.value = 0.3;
    // Cắt phần siêu trầm (< 30 Hz): loa không phát ra nhạc, chỉ làm sub ù / bụp và kích bộ chặn.
    var hp = ctx.createBiquadFilter();
    hp.type = 'highpass'; hp.frequency.value = 30; hp.Q.value = 0.7;
    var n = src;
    n.connect(hp); n = hp;
    n.connect(pre); n = pre;
    filters.forEach(function (b) { n.connect(b); n = b; });
    n.connect(lim); lim.connect(ctx.destination);
  }
  function apply() {
    if (!el || !want) return;
    var mx = 0;
    filters.forEach(function (b, i) { b.gain.value = want[i] || 0; if (want[i] > mx) mx = want[i]; });
    pre.gain.value = Math.pow(10, -mx * 0.5 / 20); // chừa khoảng trống; phần đỉnh còn lại do bộ chặn lo
  }
  function tick() {
    try {
      if (!AC || !want) return;
      var v = document.querySelector('video');
      if (!v) return;
      var flat = want.every(function (x) { return !x; });
      if (!el && flat) return; // EQ phẳng: không cần nối gì
      if (!v.paused || el) build(v);
      if (ctx && ctx.state === 'suspended' && el && !v.paused) ctx.resume().catch(function () {});
      apply();
    } catch (e) {}
  }
  window.__mrtEq = function (g) { want = g; tick(); };
  window.__mrtEqState = function () { return ctx ? ctx.state + (el ? '+eq' : '') : 'none'; };
  setInterval(tick, 1000);
})();
''';

/// Điện thoại cầm dọc: khung video nhỏ nằm ngang làm YouTube tưởng máy xoay ngang → tự đổi
/// bố cục / khởi động lại trình phát liên tục (tiếng khựng). Báo cho trang là máy đang cầm dọc.
const portraitJs = r'''
(function () {
  if (window.__mrtPortrait) return;
  window.__mrtPortrait = true;
  try {
    var mm = window.matchMedia.bind(window);
    window.matchMedia = function (q) {
      var s = String(q);
      if (/orientation\s*:\s*landscape/i.test(s)) return mm('(max-width: 0px) and (min-width: 1px)');
      if (/orientation\s*:\s*portrait/i.test(s)) return mm('all');
      return mm(q);
    };
  } catch (e) {}
  try {
    var o = { type: 'portrait-primary', angle: 0, onchange: null,
      addEventListener: function () {}, removeEventListener: function () {}, dispatchEvent: function () { return true; },
      lock: function () { return Promise.reject(new Error('no')); }, unlock: function () {} };
    Object.defineProperty(screen, 'orientation', { get: function () { return o; }, configurable: true });
  } catch (e) {}
  try { Object.defineProperty(window, 'orientation', { get: function () { return 0; }, configurable: true }); } catch (e) {}
  window.addEventListener('orientationchange', function (e) { e.stopImmediatePropagation(); }, true);
})();
''';

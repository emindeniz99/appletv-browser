'use strict';
// The phone remote's panel (docs/remote.md). Served by the TV; talks to it over one WebSocket.
// Every message either way is nacl.secretbox-sealed under a key derived from the pairing secret,
// which arrives in the URL fragment and never reaches the server. Text from the TV goes through
// textContent, never innerHTML.
(function () {
  var nacl = window.nacl;
  var SECRET_KEY = 'tvremote.secret';
  var SPEED_KEY = 'tvremote.speed';

  // ---- Strings -----------------------------------------------------------------------------

  var STRINGS = {
    en: {
      connecting: 'Connecting…', connected: 'Connected to the TV', onTV: 'On the TV: ',
      privateTab: 'The TV shows a private tab', offline: 'Not connected to the TV, retrying…',
      unpairedTitle: 'Not paired',
      unpairedText: "On the TV, open the menu, choose Phone Remote, and scan the code with your phone's camera.",
      forgotten: 'The TV forgot this phone. Scan the code on the TV again.',
      padHint: 'Drag to move · tap to click · two fingers to scroll', click: 'Click', speed: 'Speed',
      tvAsks: 'The TV asks for', text: 'text', fill: 'Fill', go: 'Fill and Go',
      openPlaceholder: 'Address or search', open: 'Open', openNewTab: 'Open in New Tab', newTab: 'New Tab',
      typeTab: 'Type', tabsTab: 'Tabs', favoritesTab: 'Favorites',
      noTabs: 'No tabs', noFavorites: 'No favorites yet', sent: 'Sent', opened: 'Opened on the TV',
      openedNewTab: 'Opened in a new tab', close: 'Close',
      inPage: 'In the page', player: 'TV player', live: 'LIVE', video: 'Video',
      'no-prompt': 'The TV is not asking for text', 'tab-gone': 'That tab is gone',
      'no-media': 'Nothing is playing on the TV', 'favorite-gone': 'That favorite is gone',
      busy: 'The TV is busy, try again',
      remoteTab: 'Remote', pageTab: 'Page', back: 'Back', menu: 'Menu', home: 'Home', select: 'Select',
      screenHint: 'On the TV now. Tap one to press it.', screenEmpty: 'Nothing to press on this screen.',
      field: 'Text field', noPage: 'No page on the TV.', privatePage: 'Private tab',
      sitePrivate: 'In a private tab, changes here last until the private tabs are closed.', zoomOut: 'Zoom Out', zoomIn: 'Zoom In',
      fit: 'Fit to Width', clearData: 'Clear Site Data', resetSite: 'Reset This Site',
      setHome: 'Set as Home Page', 'home-set': 'This page is now the home page',
      confirmClear: 'Clear this site\'s cookies, caches and stored data? You\'ll be signed out of it.',
      confirmClearPrivate: 'Clear the cookies and data this site keeps in your private tabs?',
      confirmReset: 'Every setting for this site goes back to Default, and its hidden elements show again. Reset?',
      requestAs: 'Request As', dark: 'Dark Pages', pointer: 'Pointer Mode', autoplay: 'Autoplay',
      popups: 'Pop-ups', javaScript: 'JavaScript', blocking: 'Block Ads and Trackers',
      cookieBanners: 'Answer Cookie Banners', trackingParameters: 'Remove Tracking Parameters',
      minimumFontSize: 'Minimum Font Size', textSize: 'Text Size', boldText: 'Bolder Text',
      hideStickyBars: 'Hide Sticky Bars', pageGroup: 'Page', readingGroup: 'Reading',
      privacyGroup: 'Privacy & Security',
      defaultIs: 'Default ({0})', 'default': 'Default', on: 'On', off: 'Off', allow: 'Allow', block: 'Block',
      afterClick: 'After a Click', cursor: 'Cursor', scroll: 'Scroll', unchanged: 'Unchanged',
      appleTV: 'Apple TV', iPhone: 'iPhone', iPad: 'iPad', desktop: 'Desktop',
      cleared: 'Site data cleared', reset: 'The site follows Settings again',
      'clear-unsupported': "This version of tvOS can't clear one site's data", 'no-site': 'This page has no site',
      'no-page': 'No page on the TV', dimmed: 'Not available here', 'screen-changed': 'The TV screen changed, try again',
      disabled: 'That button is dimmed on the TV', 'not-pressed': 'The TV did not press it',
      'nothing-focused': 'Nothing is selected on the TV'
    },
    tr: {
      connecting: 'Bağlanıyor…', connected: 'TV’ye bağlı', onTV: 'TV’de: ',
      privateTab: 'TV gizli bir sekme gösteriyor', offline: 'TV’ye bağlı değil, yeniden deneniyor…',
      unpairedTitle: 'Eşleşmedi',
      unpairedText: 'TV’de menüyü açın, Telefon Kumandası’nı seçin ve kodu telefonunuzun kamerasıyla okutun.',
      forgotten: 'TV bu telefonu unuttu. TV’deki kodu yeniden okutun.',
      padHint: 'Taşımak için sürükleyin · tıklamak için dokunun · kaydırmak için iki parmak',
      click: 'Tıkla', speed: 'Hız',
      tvAsks: 'TV şunu istiyor:', text: 'metin', fill: 'Doldur', go: 'Doldur ve Git',
      openPlaceholder: 'Adres veya arama', open: 'Aç', openNewTab: 'Yeni Sekmede Aç', newTab: 'Yeni Sekme',
      typeTab: 'Yaz', tabsTab: 'Sekmeler', favoritesTab: 'Favoriler',
      noTabs: 'Sekme yok', noFavorites: 'Henüz favori yok', sent: 'Gönderildi', opened: 'TV’de açıldı',
      openedNewTab: 'Yeni sekmede açıldı', close: 'Kapat',
      inPage: 'Sayfada', player: 'TV oynatıcısı', live: 'CANLI', video: 'Video',
      'no-prompt': 'TV metin istemiyor', 'tab-gone': 'O sekme artık yok',
      'no-media': 'TV’de oynatılan bir şey yok', 'favorite-gone': 'O favori artık yok',
      busy: 'TV meşgul, yeniden deneyin',
      remoteTab: 'Kumanda', pageTab: 'Sayfa', back: 'Geri', menu: 'Menü', home: 'Ana Sayfa', select: 'Seç',
      screenHint: 'Şu an TV’de. Basmak için birine dokunun.', screenEmpty: 'Bu ekranda basılacak bir şey yok.',
      field: 'Metin alanı', noPage: 'TV’de sayfa yok.', privatePage: 'Gizli sekme',
      sitePrivate: 'Gizli sekmede buradaki değişiklikler gizli sekmeler kapanana kadar geçerlidir.', zoomOut: 'Uzaklaştır', zoomIn: 'Yakınlaştır',
      fit: 'Genişliğe Sığdır', clearData: 'Site Verilerini Temizle', resetSite: 'Bu Siteyi Sıfırla',
      setHome: 'Ana Sayfa Yap', 'home-set': 'Bu sayfa artık ana sayfa',
      confirmClear: 'Bu sitenin çerezleri, önbellekleri ve sakladığı veriler silinsin mi? Siteden çıkış yapmış olursunuz.',
      confirmClearPrivate: 'Bu sitenin gizli sekmelerinizde tuttuğu çerezler ve veriler silinsin mi?',
      confirmReset: 'Bu sitenin her ayarı Varsayılan’a döner ve gizlenen öğeleri yeniden görünür. Sıfırlansın mı?',
      requestAs: 'Şöyle İste', dark: 'Koyu Sayfalar', pointer: 'İmleç Modu', autoplay: 'Otomatik Oynatma',
      popups: 'Açılır Pencereler', javaScript: 'JavaScript', blocking: 'Reklamları ve İzleyicileri Engelle',
      cookieBanners: 'Çerez Uyarılarını Yanıtla', trackingParameters: 'İzleme Parametrelerini Kaldır',
      minimumFontSize: 'En Küçük Yazı Boyutu', textSize: 'Metin Boyutu', boldText: 'Daha Kalın Metin',
      hideStickyBars: 'Yapışkan Çubukları Gizle', pageGroup: 'Sayfa', readingGroup: 'Okuma',
      privacyGroup: 'Gizlilik ve Güvenlik',
      defaultIs: 'Varsayılan ({0})', 'default': 'Varsayılan', on: 'Açık', off: 'Kapalı', allow: 'İzin Ver',
      block: 'Engelle', afterClick: 'Tıklamadan Sonra', cursor: 'İmleç', scroll: 'Kaydırma', unchanged: 'Değişmez',
      appleTV: 'Apple TV', iPhone: 'iPhone', iPad: 'iPad', desktop: 'Masaüstü',
      cleared: 'Site verileri temizlendi', reset: 'Site yeniden Ayarlar’a uyuyor',
      'clear-unsupported': 'tvOS’un bu sürümü tek bir sitenin verilerini temizleyemiyor',
      'no-site': 'Bu sayfanın sitesi yok', 'no-page': 'TV’de sayfa yok', dimmed: 'Burada kullanılamaz',
      'screen-changed': 'TV ekranı değişti, yeniden deneyin', disabled: 'O düğme TV’de soluk',
      'not-pressed': 'TV ona basamadı', 'nothing-focused': 'TV’de seçili bir şey yok'
    }
  };
  var lang = (navigator.language || 'en').toLowerCase().indexOf('tr') === 0 ? 'tr' : 'en';
  function t(key) { return STRINGS[lang][key] || STRINGS.en[key] || key; }

  var $ = function (id) { return document.getElementById(id); };

  function translatePage() {
    document.documentElement.lang = lang;
    document.querySelectorAll('[data-t]').forEach(function (node) { node.textContent = t(node.getAttribute('data-t')); });
    document.querySelectorAll('[data-t-placeholder]').forEach(function (node) {
      node.placeholder = t(node.getAttribute('data-t-placeholder'));
    });
  }

  var toastTimer = null;
  function toast(text, warn) {
    var node = $('toast');
    node.textContent = '';
    var span = document.createElement('span');
    span.textContent = text;
    node.appendChild(span);
    node.className = 'toast show' + (warn ? ' warn' : '');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { node.className = 'toast'; }, 2200);
  }

  function status(text, on) {
    $('status').textContent = text;
    $('dot').className = on ? 'dot on' : 'dot';
  }

  // ---- Pairing ------------------------------------------------------------------------------

  function utf8(text) { return new TextEncoder().encode(text); }
  function concat(a, b) { var out = new Uint8Array(a.length + b.length); out.set(a, 0); out.set(b, a.length); return out; }
  function base64(bytes) { var s = ''; for (var i = 0; i < bytes.length; i++) { s += String.fromCharCode(bytes[i]); } return btoa(s); }
  function base64url(bytes) { return base64(bytes).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''); }
  function fromBase64url(text) {
    if (!/^[A-Za-z0-9_-]+$/.test(text)) { return null; }
    var s = text.replace(/-/g, '+').replace(/_/g, '/');
    while (s.length % 4) { s += '='; }
    try {
      var raw = atob(s), out = new Uint8Array(raw.length);
      for (var i = 0; i < raw.length; i++) { out[i] = raw.charCodeAt(i); }
      return out;
    } catch (e) { return null; }
  }

  // The secret from the QR code's fragment, kept for the next visit; the fragment is then removed
  // from the address bar so it is not shared by accident.
  function readSecret() {
    var match = /(?:^#|&)s=([A-Za-z0-9_-]+)/.exec(location.hash);
    if (match) {
      var fresh = fromBase64url(match[1]);
      history.replaceState(null, '', location.pathname);
      if (fresh && fresh.length === 32) {
        try { localStorage.setItem(SECRET_KEY, match[1]); } catch (e) {}
        return fresh;
      }
    }
    var saved = null;
    try { saved = localStorage.getItem(SECRET_KEY); } catch (e) {}
    var bytes = saved && fromBase64url(saved);
    return bytes && bytes.length === 32 ? bytes : null;
  }

  var secret = readSecret();
  var key = null, token = null;
  if (secret) {
    key = nacl.hash(concat(utf8('tvremote/v1/key'), secret)).subarray(0, 32);
    token = base64url(nacl.hash(concat(utf8('tvremote/v1/token'), secret)).subarray(0, 18));
  }

  function forget() {
    try { localStorage.removeItem(SECRET_KEY); } catch (e) {}
    secret = key = token = null;
    showUnpaired(t('forgotten'));
  }

  function showUnpaired(text) {
    status(t('unpairedTitle'), false);
    document.querySelectorAll('.panel').forEach(function (panel) { panel.classList.remove('active'); });
    $('unpaired').hidden = false;
    $('unpaired').classList.add('active');
    if (text) { $('unpaired').querySelector('p').textContent = text; }
    $('bar').hidden = true;
  }

  // ---- Connection ---------------------------------------------------------------------------
  // Reconnects with a jittered backoff (0.5 s doubling to 10 s); a keepalive every 15 s keeps the
  // TV from closing an idle socket (it closes after 45 s).

  var conn = { ws: null, challenge: null, sent: 0, received: 0, failures: 0, retry: null };

  function connect() {
    if (conn.ws || !token || document.hidden) { return; }
    clearTimeout(conn.retry);
    var ws = new WebSocket('ws://' + location.host + '/ws', ['tvremote.v1', 'tvremote.token.' + token]);
    ws.binaryType = 'arraybuffer';
    conn.ws = ws;
    conn.challenge = null;
    conn.sent = 0;
    conn.received = 0;
    ws.onmessage = function (event) {
      if (conn.ws !== ws || !(event.data instanceof ArrayBuffer)) { return; }
      var message = openMessage(new Uint8Array(event.data));
      // The TV counts its messages too; an old one replayed into this socket is dropped.
      if (!message || typeof message.n !== 'number' || message.n <= conn.received) { return; }
      conn.received = message.n;
      handle(message);
    };
    ws.onclose = function (event) {
      if (conn.ws !== ws) { return; }
      conn.ws = null;
      conn.challenge = null;
      if (event.code === 4401) { forget(); return; }
      status(t('offline'), false);
      if (document.hidden || !token) { return; }
      var delay = Math.min(10000, 500 * Math.pow(2, conn.failures)) * (0.75 + Math.random() * 0.5);
      conn.failures = Math.min(conn.failures + 1, 6);
      conn.retry = setTimeout(connect, delay);
    };
  }

  function disconnect() {
    clearTimeout(conn.retry);
    if (conn.ws) { var ws = conn.ws; conn.ws = null; ws.close(1000); }
  }

  function openMessage(bytes) {
    if (bytes.length < 24 + 16) { return null; }
    var plain = nacl.secretbox.open(bytes.subarray(24), bytes.subarray(0, 24), key);
    if (!plain) { return null; }
    try { return JSON.parse(new TextDecoder().decode(plain)); } catch (e) { return null; }
  }

  function send(message) {
    if (!conn.ws || conn.ws.readyState !== WebSocket.OPEN || !conn.challenge) { return false; }
    message.ch = conn.challenge;
    message.n = ++conn.sent;
    var nonce = nacl.randomBytes(24);
    conn.ws.send(concat(nonce, nacl.secretbox(utf8(JSON.stringify(message)), nonce, key)));
    return true;
  }

  function handle(message) {
    switch (message.t) {
      case 'hello':
        conn.challenge = message.ch;
        conn.failures = 0;
        status(t('connected'), true);
        break;
      case 'state':
        render(message);
        break;
      case 'notice':
        toast(t(message.code), message.warn !== false);
        break;
    }
  }

  // ---- Trackpad -----------------------------------------------------------------------------
  // One finger moves; a tap (under 200 ms and 10 px) clicks; a second tap within 300 ms is the
  // second click of a double click; two fingers scroll. Moves add up and go out once per animation
  // frame as whole points, keeping the fraction for the next frame, so slow moves are not lost.

  var pad = { move: { x: 0, y: 0 }, scroll: { x: 0, y: 0 }, frame: false, gesture: null, lastTap: 0 };

  function speed() { return parseFloat($('speed').value) || 2.5; }

  function queue(kind, dx, dy) {
    var total = kind === 'm' ? pad.move : pad.scroll;
    total.x += dx;
    total.y += dy;
    if (!pad.frame) { pad.frame = true; requestAnimationFrame(flush); }
  }

  function emit(kind, total) {
    var x = Math.trunc(total.x), y = Math.trunc(total.y);
    if (!x && !y) { return; }
    total.x -= x;
    total.y -= y;
    send({ t: kind, dx: x, dy: y });
  }

  function flush() {
    pad.frame = false;
    emit('m', pad.move);
    emit('s', pad.scroll);
  }

  function tap() {
    flush();
    var now = Date.now();
    if (now - pad.lastTap < 300) { pad.lastTap = 0; send({ t: 'd' }); } else { pad.lastTap = now; send({ t: 'c' }); }
  }

  function center(list) {
    var x = 0, y = 0;
    for (var i = 0; i < list.length; i++) { x += list[i].clientX; y += list[i].clientY; }
    return { x: x / list.length, y: y / list.length };
  }

  function begin(point, fingers) {
    pad.gesture = { start: Date.now(), origin: point, last: point, fingers: fingers, moved: false };
  }

  function track(point, fingers) {
    var g = pad.gesture;
    if (!g) { return; }
    var dx = point.x - g.last.x, dy = point.y - g.last.y;
    g.last = point;
    // A finger added or lifted moves the centre; skip that jump.
    if (fingers !== g.current) { g.current = fingers; g.fingers = Math.max(g.fingers, fingers); return; }
    if (Math.abs(point.x - g.origin.x) > 10 || Math.abs(point.y - g.origin.y) > 10) { g.moved = true; }
    if (fingers >= 2) { queue('s', -dx * 2, -dy * 2); } else { queue('m', dx * speed(), dy * speed()); }
  }

  function end() {
    var g = pad.gesture;
    pad.gesture = null;
    if (g && !g.moved && g.fingers === 1 && Date.now() - g.start < 200) { tap(); }
  }

  function setupPad() {
    var surface = $('surface');
    try { var saved = localStorage.getItem(SPEED_KEY); if (saved) { $('speed').value = saved; } } catch (e) {}
    $('speed').oninput = function () { try { localStorage.setItem(SPEED_KEY, $('speed').value); } catch (e) {} };
    $('click').onclick = function () { flush(); send({ t: 'c' }); };

    surface.addEventListener('touchstart', function (event) {
      event.preventDefault();
      if (!pad.gesture) { begin(center(event.touches), event.touches.length); pad.gesture.current = event.touches.length; }
      else { track(center(event.touches), event.touches.length); }
    }, { passive: false });
    surface.addEventListener('touchmove', function (event) {
      event.preventDefault();
      track(center(event.touches), event.touches.length);
    }, { passive: false });
    surface.addEventListener('touchend', function (event) {
      event.preventDefault();
      if (event.touches.length === 0) { end(); } else { track(center(event.touches), event.touches.length); }
    }, { passive: false });
    surface.addEventListener('touchcancel', function () { pad.gesture = null; });

    // A Mac or PC browser: drag with the button held, click, and the wheel scrolls.
    surface.addEventListener('mousedown', function (event) {
      begin({ x: event.clientX, y: event.clientY }, 1);
      pad.gesture.current = 1;
    });
    window.addEventListener('mousemove', function (event) {
      if (pad.gesture && event.buttons) { track({ x: event.clientX, y: event.clientY }, 1); }
    });
    window.addEventListener('mouseup', function () { if (pad.gesture) { end(); } });
    surface.addEventListener('wheel', function (event) {
      event.preventDefault();
      queue('s', event.deltaX, event.deltaY);
    }, { passive: false });
  }

  // ---- Now Playing --------------------------------------------------------------------------
  // The TV sends the playhead only when it changes course; between messages the panel moves it
  // on by itself from when the state arrived.

  var media = null, mediaAt = 0, seeking = false;

  function formatTime(seconds) {
    seconds = Math.max(0, Math.floor(seconds));
    var h = Math.floor(seconds / 3600), m = Math.floor(seconds / 60) % 60, s = seconds % 60;
    return (h ? h + ':' + String(m).padStart(2, '0') : String(m)) + ':' + String(s).padStart(2, '0');
  }

  function playhead() {
    var time = media.time + (media.playing ? (performance.now() - mediaAt) / 1000 * media.rate : 0);
    return media.duration != null ? Math.min(time, media.duration) : time;
  }

  function tick() {
    if (!media || seeking) { return; }
    var time = playhead();
    $('mediaTime').textContent = formatTime(time);
    if (media.duration != null) { $('mediaSeek').value = String(time); }
  }

  function renderMedia(next) {
    media = next || null;
    mediaAt = performance.now();
    $('media').hidden = !media;
    if (!media) { return; }
    $('mediaTitle').textContent = media.title || t('video');
    $('mediaWhere').textContent = media.native ? t('player') : t('inPage');
    $('mediaToggle').textContent = media.playing ? '❚❚' : '▶';
    var live = media.duration == null;
    $('mediaSeek').hidden = live;
    if (!live) { $('mediaSeek').max = String(media.duration); }
    $('mediaDuration').textContent = live ? t('live') : formatTime(media.duration);
    tick();
  }

  function mediaCommand(command, localTime) {
    if (media && localTime !== undefined) {
      media.time = Math.max(0, media.duration != null ? Math.min(localTime, media.duration) : localTime);
      mediaAt = performance.now();
      tick();
    }
    send(command);
  }

  // ---- Screen list --------------------------------------------------------------------------
  // On a screen without the pointer (the menu, the start page, a panel, the tab grid) the TV sends
  // its controls; a tap presses one, named by the list's id and its place in it, so a tap on a
  // list the TV has since replaced presses nothing.

  function renderScreen(screen) {
    $('screen').hidden = !screen;
    $('pointer').hidden = !!screen;
    if (!screen) { return; }
    var list = $('screenList');
    list.textContent = '';
    var index = 0;
    (screen.sections || []).forEach(function (section) {
      if (section.title) {
        var h = document.createElement('h2');
        h.textContent = section.title;
        list.appendChild(h);
      }
      var group = document.createElement('div');
      group.className = 'controls';
      section.controls.forEach(function (control) {
        var place = index++;
        var button = document.createElement('button');
        button.type = 'button';
        if (control.f) { button.className = 'focused'; }
        button.disabled = !!control.d;
        var label = document.createElement('span');
        label.textContent = control.l || (control.k === 'field' ? t('field') : '');
        button.appendChild(label);
        var value = control.k === 'toggle' ? (control.v === '1' ? t('on') : control.v === '0' ? t('off') : control.v)
          : control.v;
        if (value || control.s) {
          var detail = document.createElement('span');
          detail.className = 'value';
          detail.textContent = value || '✓';
          button.appendChild(detail);
        }
        button.onclick = function () { send({ t: 'ctl', id: screen.id, i: place }); };
        group.appendChild(button);
      });
      list.appendChild(group);
    });
    if (!index) {
      var none = document.createElement('p');
      none.className = 'muted';
      none.textContent = t('screenEmpty');
      list.appendChild(none);
    }
  }

  // ---- Page ---------------------------------------------------------------------------------
  // The page's zoom and This Site's choices for its site. Nothing changes unless a button is
  // pressed or a choice is picked; the TV dims what This Site dims.

  var CHOICES = {
    requestAs: ['appleTV', 'iPhone', 'iPad', 'desktop'], dark: ['on', 'off'], pointer: ['cursor', 'scroll'],
    autoplay: ['block'], popups: ['block', 'allow'], javaScript: ['off'],
    minimumFontSize: ['0', '14', '16', '18', '20', '24'],
    textSize: ['50', '75', '90', '100', '110', '125', '150', '175', '200'],
    boldText: ['on', 'off'], hideStickyBars: ['on', 'off']
  };
  // The TV sends the rows in This Site's order; a heading goes before each of its sections.
  var GROUPS = { pointer: 'pageGroup', minimumFontSize: 'readingGroup', cookieBanners: 'privacyGroup' };

  function valueLabel(key, value) {
    if (key === 'textSize') { return value + '%'; }
    if (key === 'minimumFontSize') { return value === '0' ? t('off') : value + ' px'; }
    return t(value);
  }

  function defaultLabel(setting) {
    switch (setting.key) {
      case 'autoplay': return t('allow');
      case 'javaScript': return t('on');
      case 'popups': return t('defaultIs').replace('{0}', t('afterClick'));
      case 'pointer': return t('defaultIs').replace('{0}', t(setting.fallback || 'unchanged'));
      default:
        return setting.fallback ? t('defaultIs').replace('{0}', valueLabel(setting.key, setting.fallback)) : t('default');
    }
  }

  function settingRow(setting) {
    var row = document.createElement('label');
    row.className = 'setting' + (setting.enabled ? '' : ' off');
    var name = document.createElement('span');
    name.textContent = t(setting.key);
    row.appendChild(name);
    if (!CHOICES[setting.key]) {
      var box = document.createElement('input');
      box.type = 'checkbox';
      box.checked = setting.value === 'on';
      box.disabled = !setting.enabled;
      box.onchange = function () { send({ t: 'site', key: setting.key, value: box.checked ? 'on' : 'off' }); };
      row.appendChild(box);
      return row;
    }
    var select = document.createElement('select');
    var options = [[null, defaultLabel(setting)]].concat(CHOICES[setting.key].map(function (value) {
      return [value, valueLabel(setting.key, value)];
    }));
    options.forEach(function (option) {
      var node = document.createElement('option');
      node.value = option[0] === null ? '' : option[0];
      node.textContent = option[1];
      select.appendChild(node);
    });
    select.value = setting.value || '';
    select.disabled = !setting.enabled;
    select.onchange = function () { send({ t: 'site', key: setting.key, value: select.value || null }); };
    row.appendChild(select);
    return row;
  }

  var siteKey = null;

  function renderSite(site) {
    $('pageNone').hidden = !!site;
    $('pageBody').hidden = !site;
    if (!site) { siteKey = null; return; }
    $('siteName').textContent = site.name || (site.isPrivate ? t('privatePage') : '');
    $('zoomReset').textContent = Math.round(site.zoom * 100) + '%';
    var actions = site.actions || {};
    $('fit').disabled = !actions.fit;
    $('setHome').disabled = !actions.home;
    $('clearData').disabled = !actions.clear;
    $('resetSite').disabled = !actions.reset;
    $('sitePrivate').hidden = !site.isPrivate;
    $('siteData').hidden = !(site.settings || []).length;
    // Rebuilt only when it changed, so a choice list the user has open is not replaced under them.
    var key = JSON.stringify([site.name, site.isPrivate, site.settings]);
    if (key === siteKey) { return; }
    siteKey = key;
    var box = $('siteSettings');
    box.textContent = '';
    (site.settings || []).forEach(function (setting) {
      if (GROUPS[setting.key]) {
        var heading = document.createElement('h3');
        heading.className = 'group';
        heading.textContent = t(GROUPS[setting.key]);
        box.appendChild(heading);
      }
      box.appendChild(settingRow(setting));
    });
    box.hidden = !box.children.length;
  }

  // ---- State --------------------------------------------------------------------------------

  var state = null, promptKey = null;

  function host(url) { try { return new URL(url).host || url; } catch (e) { return url; } }

  function item(title, subtitle, active, onOpen, onClose) {
    var li = document.createElement('li');
    if (active) { li.className = 'active'; }
    var main = document.createElement('div');
    main.className = 'main';
    var a = document.createElement('span'); a.className = 'title'; a.textContent = title;
    var b = document.createElement('span'); b.className = 'host'; b.textContent = subtitle;
    main.appendChild(a); main.appendChild(b);
    main.onclick = onOpen;
    li.appendChild(main);
    if (onClose) {
      var close = document.createElement('button');
      close.type = 'button'; close.className = 'icon'; close.textContent = '✕';
      close.setAttribute('aria-label', t('close'));
      close.onclick = onClose;
      li.appendChild(close);
    }
    return li;
  }

  function empty(text) { var li = document.createElement('li'); li.className = 'empty'; li.textContent = text; return li; }

  function render(next) {
    state = next;
    status(state.page ? t('onTV') + (state.page.title || host(state.page.url)) : t('connected'), true);

    var tabs = $('tabList');
    tabs.textContent = '';
    (state.tabs || []).forEach(function (tab) {
      tabs.appendChild(item(tab.title || host(tab.url) || t('newTab'), host(tab.url), tab.active,
        function () { if (!tab.active) { send({ t: 'tab', op: 'select', id: tab.id }); } },
        function () { send({ t: 'tab', op: 'close', id: tab.id }); }));
    });
    if (!tabs.children.length) { tabs.appendChild(empty(t('noTabs'))); }

    var favorites = $('favList');
    favorites.textContent = '';
    (state.favorites || []).forEach(function (favorite) {
      favorites.appendChild(item(favorite.title, host(favorite.url), false, function () {
        if (send({ t: 'fav', id: favorite.id })) { toast(t('opened')); }
      }));
    });
    if (!favorites.children.length) { favorites.appendChild(empty(t('noFavorites'))); }

    var prompt = state.prompt;
    var nextKey = prompt ? (prompt.title || '') + '|' + prompt.secure : null;
    if (nextKey !== promptKey) {
      promptKey = nextKey;
      $('prompt').hidden = !prompt;
      if (prompt) {
        $('promptTitle').textContent = prompt.title || t('text');
        $('promptText').type = prompt.secure ? 'password' : 'text';
        $('promptText').value = '';
        show('type');
        $('promptText').focus();
      }
    }
    renderMedia(state.media);
    renderScreen(state.screen);
    renderSite(state.site);
  }

  // ---- Sections and wiring ------------------------------------------------------------------

  function show(name) {
    document.querySelectorAll('#bar button').forEach(function (node) {
      node.classList.toggle('active', node.getAttribute('data-section') === name);
    });
    document.querySelectorAll('.panel').forEach(function (panel) { panel.classList.toggle('active', panel.id === name); });
  }

  function openText(newTab) {
    var text = $('openText').value.trim();
    if (!text) { return; }
    if (send({ t: 'open', text: text, newTab: newTab })) {
      $('openText').value = '';
      toast(newTab ? t('openedNewTab') : t('opened'));
    }
  }

  function typeText(submit) {
    if (send({ t: 'type', text: $('promptText').value, submit: submit })) {
      $('promptText').value = '';
      toast(t('sent'));
    }
  }

  translatePage();
  document.querySelectorAll('#bar button').forEach(function (node) {
    node.onclick = function () { show(node.getAttribute('data-section')); };
  });
  $('openHere').onclick = function () { openText(false); };
  $('openTab').onclick = function () { openText(true); };
  $('openText').onkeydown = function (event) { if (event.key === 'Enter') { openText(false); } };
  $('promptFill').onclick = function () { typeText(false); };
  $('promptGo').onclick = function () { typeText(true); };
  $('promptText').onkeydown = function (event) { if (event.key === 'Enter') { typeText(true); } };
  $('newTab').onclick = function () { send({ t: 'tab', op: 'new' }); };
  ['back', 'menu', 'home', 'select'].forEach(function (name) {
    $('key' + name[0].toUpperCase() + name.slice(1)).onclick = function () { flush(); send({ t: 'btn', b: name }); };
  });
  $('zoomOut').onclick = function () { send({ t: 'zoom', op: 'out' }); };
  $('zoomIn').onclick = function () { send({ t: 'zoom', op: 'in' }); };
  $('zoomReset').onclick = function () { send({ t: 'zoom', op: 'reset' }); };
  $('fit').onclick = function () { send({ t: 'site', op: 'fit' }); };
  $('setHome').onclick = function () { send({ t: 'site', op: 'home' }); };
  $('clearData').onclick = function () {
    var site = state && state.site;
    if (site && confirm(site.isPrivate ? t('confirmClearPrivate') : t('confirmClear'))) { send({ t: 'site', op: 'clear' }); }
  };
  $('resetSite').onclick = function () { if (confirm(t('confirmReset'))) { send({ t: 'site', op: 'reset' }); } };
  $('mediaToggle').onclick = function () { mediaCommand({ t: 'media', op: 'toggle' }); };
  $('mediaBack').onclick = function () { if (media) { mediaCommand({ t: 'media', op: 'skip', by: -10 }, playhead() - 10); } };
  $('mediaForward').onclick = function () { if (media) { mediaCommand({ t: 'media', op: 'skip', by: 10 }, playhead() + 10); } };
  $('mediaSeek').oninput = function () { seeking = true; $('mediaTime').textContent = formatTime(parseFloat($('mediaSeek').value)); };
  $('mediaSeek').onchange = function () {
    seeking = false;
    var time = parseFloat($('mediaSeek').value);
    mediaCommand({ t: 'media', op: 'seek', to: time }, time);
  };
  setInterval(tick, 250);
  setInterval(function () { send({ t: 'k' }); }, 15000);
  setupPad();

  document.addEventListener('visibilitychange', function () { if (document.hidden) { disconnect(); } else { connect(); } });
  window.addEventListener('pagehide', disconnect);
  window.addEventListener('pageshow', connect);

  if (secret) { connect(); } else { showUnpaired(); }
})();

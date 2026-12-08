#if os(iOS)
import Foundation

/// JavaScript and CSS injected into tiktok.com (main frame only).
///
/// The native side (WebController) is the authority on routing: it cancels feed and video navigations and watches
/// `webView.url` for in-page (pushState) changes. These scripts only make that smoother:
///  - taps on feed / video links are caught before TikTok's router runs, so the page never changes at all;
///  - a feed page that slips through is hidden and can't scroll while the app moves to messages;
///  - feed entries in TikTok's navigation are hidden;
///  - in phone layout, the desktop messages page becomes single-pane (chat list, or one open chat);
///  - `__tokchat.diag()` returns a page outline for tuning the layout.
enum WebScripts {
    struct Options {
        var phoneLayout: Bool
        var layoutFixes: Bool
    }

    static func bootstrap(_ o: Options) -> String {
        "window.__tokchatConfig = { phone: \(o.phoneLayout), fixes: \(o.layoutFixes), css: \(jsString(css)) };\n" + main
    }

    /// A JavaScript string literal (JSON is valid JS).
    static func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s], options: [.fragmentsAllowed])) ?? Data("[\"\"]".utf8)
        let arr = String(decoding: data, as: UTF8.self)
        return String(arr.dropFirst().dropLast())
    }

    static let css = #"""
    /* Feed entries in TikTok's own navigation. */
    [data-e2e="nav-foryou"], [data-e2e="nav-explore"], [data-e2e="nav-following"], [data-e2e="nav-friends"],
    [data-e2e="nav-live"], [data-e2e="nav-for-you"],
    a[href="/foryou"], a[href^="/foryou?"], a[href="/explore"], a[href^="/explore?"],
    a[href="/following"], a[href^="/following?"], a[href="/friends"], a[href^="/friends?"],
    a[href="/live"], a[href^="/live?"], a[href="https://www.tiktok.com/foryou"], a[href="https://www.tiktok.com/explore"],
    a[href="https://www.tiktok.com/live"] { display: none !important; }

    /* TikTok's whole side navigation (logo, search, shop, LIVE, activity, upload, profile, more): the app's bottom
       bar replaces it. The placeholder is the flex column that reserves its width; the container inside is fixed. */
    [class*="DivSideNavPlaceholderContainer"], [class*="DivSideNavContainer"], [class*="DivSideNavWrapper"],
    [data-e2e="nav-search"], [data-e2e="nav-shop"], [data-e2e="nav-upload"], [data-e2e="nav-profile"],
    [data-e2e="nav-more-menu"], [data-e2e="nav-short-drama"], [data-e2e="nav-activity"], [data-e2e="nav-messages"],
    [data-tc="side"] { display: none !important; }

    /* A feed page that got through: hide it, no scrolling, while the app redirects. */
    html.tc-feed, html.tc-feed body { overflow: hidden !important; touch-action: none !important; overscroll-behavior: none !important; }
    html.tc-feed body > * { visibility: hidden !important; }
    html.tc-feed body::after {
      content: "For You is off in TokChat"; visibility: visible; position: fixed; inset: 0; display: flex;
      align-items: center; justify-content: center; font: 600 17px -apple-system, system-ui; color: #aaa; background: #000;
    }

    /* Phone layout: let the desktop site shrink to the screen. */
    html.tc-phone, html.tc-phone body { min-width: 0 !important; }
    html.tc-phone body { -webkit-text-size-adjust: 100%; }

    /* Single-pane messages (only once the columns were found; see layoutMessages). */
    html.tc-narrow.tc-msg [data-tc-anc] {
      min-width: 0 !important; max-width: 100vw !important; margin-left: 0 !important; padding-left: 0 !important;
    }
    html.tc-narrow.tc-msg [data-tc="list"] {
      width: 100vw !important; max-width: 100vw !important; min-width: 0 !important; flex: 1 1 100vw !important;
    }
    html.tc-narrow.tc-msg [data-tc="chat"], html.tc-narrow.tc-msg [data-tc="chat-extra"] { display: none !important; }
    html.tc-narrow.tc-msg.tc-chat-open [data-tc="list"] { display: none !important; }
    html.tc-narrow.tc-msg.tc-chat-open [data-tc="chat"] {
      display: flex !important; flex-direction: column; width: 100vw !important; max-width: 100vw !important;
      min-width: 0 !important; flex: 1 1 100vw !important;
    }
    """#

    private static let main = #"""
    (() => {
      if (window.__tokchat) return;
      const cfg = window.__tokchatConfig || { phone: true, fixes: true };
      const root = document.documentElement;
      const post = (m) => { try { window.webkit.messageHandlers.tokchat.postMessage(m); } catch (e) {} };

      const FEED = new Set(['/', '/foryou', '/following', '/friends', '/explore', '/live']);
      const FEED_PREFIX = ['/live/', '/foryou/', '/explore/'];
      function kind(href) {
        let u; try { u = new URL(href, location.href); } catch (e) { return null; }
        if (!/^https?:$/.test(u.protocol)) return null;
        const h = u.hostname.toLowerCase();
        if (!(h === 'tiktok.com' || h.endsWith('.tiktok.com'))) return null;
        if ((h === 'vm.tiktok.com' || h === 'vt.tiktok.com') && u.pathname.length > 1) return 'video';
        const p = u.pathname.toLowerCase().replace(/\/+$/, '') || '/';
        if (/^\/@[^/]+\/(video|photo)\/\d+/.test(p) || /^\/(video|photo|v)\/\d+/.test(p) || /^\/t\/[a-z0-9]+/.test(p)) return 'video';
        if (FEED.has(p) || FEED_PREFIX.some((x) => p.startsWith(x))) return 'feed';
        return null;
      }

      // 1. Catch feed / video link taps before the page's router (capture phase, first listener).
      const onActivate = (e) => {
        const t = e.target;
        const a = t && t.closest ? t.closest('a[href]') : null;
        if (!a) return;
        const k = kind(a.href);
        if (!k) return;
        e.preventDefault(); e.stopPropagation(); e.stopImmediatePropagation();
        if (e.type === 'click') post({ type: 'link', kind: k, url: a.href });
      };
      window.addEventListener('click', onActivate, true);
      window.addEventListener('auxclick', onActivate, true);

      // 2. Feed pages: hidden and frozen (the app redirects to messages).
      const stopKeys = new Set(['ArrowDown', 'ArrowUp', 'PageDown', 'PageUp', ' ', 'Spacebar', 'j', 'k']);
      const isFeedNow = () => kind(location.href) === 'feed';
      const block = (e) => { if (isFeedNow()) { e.preventDefault(); e.stopImmediatePropagation(); } };
      window.addEventListener('wheel', block, { capture: true, passive: false });
      window.addEventListener('touchmove', block, { capture: true, passive: false });
      window.addEventListener('keydown', (e) => { if (isFeedNow() && stopKeys.has(e.key)) block(e); }, true);

      // 3. Viewport for the phone layout (the desktop site has none, so WebKit would lay it out 980px wide).
      function setViewport() {
        if (!cfg.phone || !document.head) return;
        let m = document.querySelector('meta[name="viewport"]');
        if (!m) { m = document.createElement('meta'); m.name = 'viewport'; document.head.appendChild(m); }
        const want = 'width=device-width, initial-scale=1, viewport-fit=cover';
        if (m.content !== want) m.content = want;
      }

      // 4. Single-pane messages.
      const narrow = () => cfg.phone && cfg.fixes && window.innerWidth < 700;
      const onMessages = () => location.pathname.toLowerCase().startsWith('/messages');
      let lastState = '';
      function sendState() {
        const s = { type: 'state', messages: onMessages(), chatOpen: root.classList.contains('tc-chat-open'),
                    singlePane: !!document.querySelector('[data-tc="list"]') && root.classList.contains('tc-narrow') };
        const key = JSON.stringify(s);
        if (key !== lastState) { lastState = key; post(s); }
      }
      const isSideNav = (el) => !!(el.closest && el.closest('[class*="DivSideNav"]'));
      // A conversation row: TikTok's data-e2e if it has one, else a row in a repeated list of avatar + text rows.
      function findItem() {
        const e2e = document.querySelector('[data-e2e="chat-list-item"]');
        if (e2e) return e2e;
        const scope = document.body;
        for (const img of scope.querySelectorAll('img')) {
          if (isSideNav(img)) continue;
          let row = img.parentElement;
          while (row && row !== document.body) {
            const p = row.parentElement;
            if (!p) break;
            const r = row.getBoundingClientRect();
            const same = [...p.children].filter((c) => c.tagName === row.tagName && c.className === row.className &&
              c.querySelector('img') && Math.abs(c.getBoundingClientRect().height - r.height) < 4);
            if (r.height >= 48 && r.height <= 130 && same.length >= 3) return row;
            if (r.height > 130) break;
            row = p;
          }
        }
        return null;
      }
      const visible = (el) => { const cs = getComputedStyle(el); return cs.display !== 'none' && cs.position !== 'fixed' && cs.position !== 'absolute'; };
      // Climb from a conversation row to the level where the list column and the chat column are siblings in a
      // horizontal flex/grid row. Structural, not geometric: at phone width TikTok squeezes the chat column to ~0px
      // (that's why chats couldn't be seen), so it can't be found by its size or position.
      function markColumns() {
        const old = document.querySelector('[data-tc="list"]');
        if (old && old.isConnected && old.contains(document.querySelector('[data-tc-item-parent] > *'))) return true;
        document.querySelectorAll('[data-tc],[data-tc-anc],[data-tc-item-parent]').forEach((el) => {
          el.removeAttribute('data-tc'); el.removeAttribute('data-tc-anc'); el.removeAttribute('data-tc-item-parent');
        });
        const item = findItem();
        if (!item) return false;
        let list = item, parent = item.parentElement;
        while (parent && parent !== document.body) {
          if (isSideNav(parent)) return false;
          const cs = getComputedStyle(parent);
          const row = (cs.display.includes('flex') && !cs.flexDirection.startsWith('column')) || cs.display.includes('grid');
          const lh = list.getBoundingClientRect().height;
          const after = [...parent.children].filter((c) => c !== list && visible(c) && !isSideNav(c) &&
            (list.compareDocumentPosition(c) & Node.DOCUMENT_POSITION_FOLLOWING) && c.getBoundingClientRect().height >= lh * 0.5);
          if (row && after.length && lh >= 150) {
            list.setAttribute('data-tc', 'list');
            item.parentElement.setAttribute('data-tc-item-parent', '');
            after.forEach((c, i) => c.setAttribute('data-tc', i === 0 ? 'chat' : 'chat-extra'));
            // Columns before the list (navigation) and size limits on the way up.
            for (const c of parent.children) if (c !== list && !c.hasAttribute('data-tc') && visible(c)) c.setAttribute('data-tc', 'side');
            let a = parent;
            while (a && a !== document.documentElement) { a.setAttribute('data-tc-anc', ''); a = a.parentElement; }
            return true;
          }
          list = parent; parent = parent.parentElement;
        }
        return false;
      }
      // An open conversation has a composer (unless messaging is restricted; a row tap opens it too).
      const hasComposer = () => { const c = document.querySelector('[data-tc="chat"]');
        return !!(c && c.querySelector('[contenteditable="true"], textarea, input[type="text"]')); };
      let listForced = false;
      let styleEl = null;
      function ensureStyle() {
        if (styleEl && styleEl.isConnected) return;
        styleEl = document.createElement('style');
        styleEl.id = 'tokchat-style';
        styleEl.textContent = cfg.css || '';
        (document.head || document.documentElement).appendChild(styleEl);
      }
      function layout() {
        ensureStyle();
        setViewport();
        root.classList.toggle('tc-phone', !!cfg.phone);
        root.classList.toggle('tc-feed', isFeedNow());
        const msg = onMessages() && cfg.fixes;
        root.classList.toggle('tc-narrow', narrow());
        if (msg && narrow()) {
          if (!root.classList.contains('tc-msg')) {
            if (markColumns()) root.classList.add('tc-msg');
          } else if (!document.querySelector('[data-tc="list"]')?.isConnected) {
            root.classList.remove('tc-msg', 'tc-chat-open');
          }
          if (root.classList.contains('tc-msg') && !listForced && hasComposer()) root.classList.add('tc-chat-open');
        } else {
          root.classList.remove('tc-msg', 'tc-chat-open');
        }
        sendState();
      }
      // Opening a chat from the list (not the row's ⋯ menu).
      window.addEventListener('click', (e) => {
        const t = e.target;
        if (!t || !t.closest || !root.classList.contains('tc-msg')) return;
        const row = t.closest('[data-e2e="chat-list-item"], [data-tc-item-parent] > *');
        if (!row) return;
        const menu = t.closest('button, [role="button"], [aria-haspopup], [class*="More"], [class*="Menu"]');
        if (menu && row.contains(menu) && menu !== row) return;
        listForced = false;
        root.classList.add('tc-chat-open');
        sendState();
      }, true);

      let queued = false;
      const schedule = () => { if (queued) return; queued = true; requestAnimationFrame(() => { queued = false; layout(); }); };
      new MutationObserver(schedule).observe(document, { childList: true, subtree: true });
      window.addEventListener('resize', schedule);
      for (const fn of ['pushState', 'replaceState']) {
        const orig = history[fn];
        history[fn] = function () { const r = orig.apply(this, arguments); schedule(); return r; };
      }
      window.addEventListener('popstate', schedule);
      document.addEventListener('DOMContentLoaded', schedule);

      // 5. Page outline for layout tuning (Settings > Copy page diagnostics).
      function diag() {
        const out = [];
        out.push('url ' + location.href);
        out.push('viewport ' + innerWidth + 'x' + innerHeight + ' dpr ' + devicePixelRatio + ' cfg ' + JSON.stringify(cfg));
        out.push('classes ' + root.className);
        const it = findItem();
        out.push('item ' + (it ? (it.getAttribute('data-e2e') || it.tagName + '.' + String(it.className).slice(0, 80)) : 'none') +
          ' list ' + !!document.querySelector('[data-tc="list"]') + ' chat ' + !!document.querySelector('[data-tc="chat"]') + ' composer ' + hasComposer());
        const e2e = {};
        document.querySelectorAll('[data-e2e]').forEach((el) => { const k = el.getAttribute('data-e2e'); e2e[k] = (e2e[k] || 0) + 1; });
        out.push('data-e2e ' + Object.entries(e2e).map(([k, n]) => n > 1 ? k + '×' + n : k).join(', '));
        const name = (el) => {
          let s = el.tagName.toLowerCase();
          if (el.id) s += '#' + el.id;
          const c = typeof el.className === 'string' ? el.className : '';
          const sc = c.match(/(?:Div|Span|Button|Section|Main|Nav|Header|Aside|Ul|Li|StyledLink|A|P|H\d|Img|Input|Textarea)[A-Z][A-Za-z0-9]+/g);
          if (sc) s += '.' + [...new Set(sc)].slice(0, 3).join('.');
          const d = el.getAttribute('data-e2e'); if (d) s += '[e2e=' + d + ']';
          const t = el.getAttribute('data-tc'); if (t) s += '[tc=' + t + ']';
          const r = el.getBoundingClientRect();
          s += ' ' + Math.round(r.width) + 'x' + Math.round(r.height) + '@' + Math.round(r.left) + ',' + Math.round(r.top);
          const cs = getComputedStyle(el);
          if (cs.display === 'flex' || cs.display === 'grid') s += ' ' + cs.display + (cs.flexDirection === 'column' ? '-col' : '');
          if (cs.minWidth !== '0px' && cs.minWidth !== 'auto') s += ' minW=' + cs.minWidth;
          if (cs.position === 'fixed' || cs.position === 'sticky') s += ' ' + cs.position;
          return s;
        };
        const walk = (el, depth) => {
          if (out.length > 600 || depth > 14) return;
          const r = el.getBoundingClientRect();
          if (depth > 2 && (r.width < 60 || r.height < 24) && !el.hasAttribute('data-e2e')) return;
          if (['SCRIPT', 'STYLE', 'LINK', 'META', 'svg', 'SVG', 'PATH', 'NOSCRIPT'].includes(el.tagName)) return;
          out.push('  '.repeat(depth) + name(el));
          for (const c of el.children) walk(c, depth + 1);
        };
        if (document.body) walk(document.body, 0);
        return out.join('\n').slice(0, 60000);
      }

      ensureStyle();
      root.classList.toggle('tc-feed', isFeedNow());
      window.__tokchat = {
        showList() { listForced = true; root.classList.remove('tc-chat-open'); sendState(); },
        relayout() { listForced = false; root.classList.remove('tc-msg', 'tc-chat-open'); layout(); },
        diag,
      };
      schedule();
    })();
    """#
}
#endif

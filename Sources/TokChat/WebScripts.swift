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

    /* TikTok's side navigation (logo, search, shop, LIVE, activity, upload, profile, more): the app's bottom bar
       replaces it. Off the messages page it goes entirely. On the messages page the chat list lives in a drawer
       inside it, so only the rail's pieces are hidden there (data-tc="side", marked by script). */
    html.tc-hide-nav [class*="DivSideNavPlaceholderContainer"], html.tc-hide-nav [class*="DivSideNavContainer"],
    html.tc-hide-nav [class*="DivSideNavWrapper"],
    [data-e2e="nav-search"], [data-e2e="nav-shop"], [data-e2e="nav-upload"], [data-e2e="nav-profile"],
    [data-e2e="nav-more-menu"], [data-e2e="nav-short-drama"], [data-e2e="nav-activity"], [data-e2e="nav-messages"],
    [data-tc="side"] { display: none !important; }

    /* Names and pictures TokChat remembered, for chat rows TikTok renders before it has loaded who they are. */
    [data-tc-name]::before { content: attr(data-tc-name); }
    [data-e2e="dm-new-conversation-avatar"][data-tc-avt] { position: relative; }
    [data-tc-avt]::after {
      content: ""; position: absolute; inset: 0; border-radius: 50%; z-index: 2; pointer-events: none;
      background: var(--tc-avt) center / cover no-repeat;
    }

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

    /* Single-pane messages: the chat list or the open chat fills the screen; the other pane is hidden. */
    html.tc-msg [data-tc="away"] { display: none !important; }
    html.tc-msg [data-tc="pane"] {
      position: fixed !important; top: 0 !important; left: 0 !important; right: 0 !important; bottom: 0 !important;
      width: 100vw !important; height: 100% !important; max-width: none !important; max-height: none !important;
      min-width: 0 !important; margin: 0 !important; transform: none !important; visibility: visible !important;
      opacity: 1 !important; overflow: hidden !important; background-color: var(--tc-bg, #000) !important;
    }
    /* Chat list rows span the screen (TikTok sizes them for its 360px drawer), with a pressed highlight. */
    html.tc-msg [data-e2e="dm-new-conversation-item"] {
      width: auto !important; max-width: none !important; border-radius: 14px; transition: background-color .3s ease;
    }
    /* The hover-only ⋯ menu: its 32px slot kept the times off the right edge, and on a touch screen hover sticks
       where the last touch ended, so it showed over a row's time. Hover's highlight (the row's ::before) is off too. */
    html.tc-msg [data-e2e="dm-new-conversation-item"] > [class*="DivTrailing"] { display: none !important; }
    html.tc-msg [data-e2e="dm-new-conversation-item"]:hover:not(:active)::before { opacity: 0 !important; }
    html.tc-msg [data-e2e="dm-new-conversation-item"]:active { background-color: rgba(255, 255, 255, .09) !important; transition: none; }
    /* The list scrolls under the floating tab bar; the open chat ends above the home indicator. */
    html.tc-msg:not(.tc-chat-open) [data-tc-scroll] { padding-bottom: var(--tc-list-bottom, 0px) !important; }
    html.tc-msg.tc-chat-open [data-tc="pane"] { bottom: var(--tc-chat-bottom, 0px) !important; height: auto !important; }
    /* TikTok makes the chat as tall as the window, which pushed the message box out of the shorter pane. */
    html.tc-msg.tc-chat-open [data-tc="pane"] [data-e2e="dm-new-chatbox"] { height: auto !important; max-height: 100% !important; align-self: stretch !important; }
    html.tc-hide-nav body { padding-bottom: var(--tc-list-bottom, 0px) !important; }
    /* Messages: no text selection or link previews on a long press (TokChat's message menu opens instead), and no
       hover buttons beside a message (the menu and the swipe to reply do their work; they stay clickable). */
    html.tc-chat-open [data-e2e="dm-new-message-list"], html.tc-chat-open [data-e2e="dm-new-message-list"] * {
      -webkit-user-select: none !important; user-select: none !important; -webkit-touch-callout: none !important;
    }
    html.tc-chat-open [data-e2e="dm-new-chat-item"] [class*="DivActions"] { visibility: hidden !important; }
    /* Keep chat scroll position stable when older messages load: TikTok wraps shared videos in a container that mounts
       at height:0px and expands to 320px one frame later (after its scrollTop adjustment), and sets overflow-anchor:none.
       Let those wrappers size immediately to their content, and turn native scroll anchoring on (skipping the top spacer
       so a real message stays anchored). */
    [data-e2e="dm-new-message-list"] [class*="DivCommonContainer"] > div[style*="overflow: hidden"] {
      height: auto !important; transition: none !important;
    }
    [data-e2e="dm-new-message-list"] > div { overflow-anchor: auto !important; }
    [data-e2e="dm-new-message-list"] > div > :first-child { overflow-anchor: none !important; }
    /* TikTok's own popovers while the message menu works through them (a reaction, delete or report). */
    html.tc-ghost [class*="TUXPopover-popover"] { opacity: 0 !important; }
    /* TikTok's daily limit dialog while TokChat enters its passcode. */
    .tc-limit { opacity: 0 !important; pointer-events: none !important; }

    /* The message menu (press and hold a message). */
    #tcm { position: fixed; inset: 0; z-index: 2147483646; -webkit-user-select: none; user-select: none;
      font: 17px -apple-system, system-ui, sans-serif; color: #fff; -webkit-tap-highlight-color: transparent; }
    #tcm .tcm-back { position: absolute; inset: 0; background: rgba(0, 0, 0, .42);
      -webkit-backdrop-filter: blur(20px) saturate(140%); backdrop-filter: blur(20px) saturate(140%);
      opacity: 0; transition: opacity .25s ease; }
    #tcm.tcm-on .tcm-back { opacity: 1; }
    #tcm .tcm-msg { position: fixed; overflow: hidden; pointer-events: none; will-change: transform;
      transition: transform .42s cubic-bezier(.2, .9, .25, 1.08); filter: drop-shadow(0 10px 28px rgba(0, 0, 0, .5)); }
    #tcm .tcm-glass { background: rgba(58, 58, 64, .58); -webkit-backdrop-filter: blur(28px) saturate(180%);
      backdrop-filter: blur(28px) saturate(180%); border: .5px solid rgba(255, 255, 255, .2);
      box-shadow: inset 0 1px 0 rgba(255, 255, 255, .14), 0 12px 32px rgba(0, 0, 0, .38); }
    #tcm .tcm-react, #tcm .tcm-acts { position: fixed; opacity: 0; transform: scale(.5);
      transition: transform .38s cubic-bezier(.2, .9, .3, 1.2), opacity .2s ease; }
    #tcm.tcm-on .tcm-react, #tcm.tcm-on .tcm-acts { opacity: 1; transform: none; }
    #tcm .tcm-react { border-radius: 30px; padding: 5px 6px; display: grid; grid-template-columns: repeat(7, 42px); gap: 0; }
    #tcm .tcm-react.tcm-all { grid-template-columns: repeat(6, 42px); border-radius: 24px; }
    #tcm .tcm-react button { width: 42px; height: 42px; border: 0; padding: 0; background: none; border-radius: 50%;
      font-size: 27px; line-height: 42px; color: #fff; transition: transform .15s ease, background-color .15s ease; }
    #tcm .tcm-react button:active { transform: scale(1.3); background: rgba(255, 255, 255, .16); }
    #tcm .tcm-react .tcm-more { font-size: 22px; font-weight: 600; color: rgba(255, 255, 255, .75); }
    #tcm .tcm-acts { width: 250px; border-radius: 16px; overflow: hidden; }
    #tcm .tcm-acts button { display: flex; align-items: center; justify-content: space-between; width: 100%;
      padding: 0 16px; height: 46px; border: 0; background: none; color: #fff; font: inherit; text-align: left; }
    #tcm .tcm-acts button + button { border-top: .5px solid rgba(255, 255, 255, .14); }
    #tcm .tcm-acts button:active { background: rgba(255, 255, 255, .14); }
    #tcm .tcm-acts button.tcm-red { color: #ff453a; }
    #tcm .tcm-acts svg { width: 20px; height: 20px; flex: none; }
    #tcm .tcm-alert { position: fixed; left: 50%; top: 50%; width: 270px; margin-left: -135px; border-radius: 16px;
      overflow: hidden; text-align: center; transform: translateY(-50%) scale(1.1); opacity: 0;
      transition: transform .3s cubic-bezier(.2, .9, .3, 1.1), opacity .2s ease; }
    #tcm.tcm-on .tcm-alert { transform: translateY(-50%); opacity: 1; }
    #tcm .tcm-alert p { margin: 0; padding: 18px 16px 16px; font-size: 15px; line-height: 1.35; }
    #tcm .tcm-alert b { display: block; font-size: 17px; margin-bottom: 4px; }
    #tcm .tcm-alert div { display: flex; border-top: .5px solid rgba(255, 255, 255, .16); }
    #tcm .tcm-alert button { flex: 1; height: 44px; border: 0; background: none; color: #0a84ff; font: inherit; }
    #tcm .tcm-alert button + button { border-left: .5px solid rgba(255, 255, 255, .16); }
    #tcm .tcm-alert button.tcm-red { color: #ff453a; font-weight: 600; }
    /* "Replying to" above the message box: slides in, and its × is a finger-sized target (TikTok's is 16px). */
    [data-e2e="dm-new-ref-message"] { animation: tc-rise .28s cubic-bezier(.2, .9, .3, 1); }
    [data-e2e="dm-new-ref-close-btn"] { position: relative !important; }
    [data-e2e="dm-new-ref-close-btn"]::after { content: ""; position: absolute; inset: -14px -16px -14px -14px; }
    @keyframes tc-rise { from { opacity: 0; transform: translateY(10px); } }

    /* Ancestors must not become the containing block of the fixed pane. */
    html.tc-msg [data-tc-anc] {
      transform: none !important; filter: none !important; backdrop-filter: none !important; perspective: none !important;
      contain: none !important; will-change: auto !important;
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

      let lastChatItem = null, lastChatItemKey = '', lastChatItemAt = 0;
      // 1. Catch feed / video link taps before the page's router (capture phase, first listener).
      const onActivate = (e) => {
        const t = e.target;
        const a = t && t.closest ? t.closest('a[href]') : null;
        if (!a) return;
        const k = kind(a.href);
        if (!k) return;
        const item = a.closest('[data-e2e="dm-new-chat-item"]');
        if (item) { lastChatItem = item; lastChatItemKey = item.id || ''; lastChatItemAt = Date.now(); }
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
      // Not zoomable: no pinch or double-tap zoom, and no zooming in when the message box takes focus.
      function setViewport() {
        if (!cfg.phone || !document.head) return;
        let m = document.querySelector('meta[name="viewport"]');
        if (!m) { m = document.createElement('meta'); m.name = 'viewport'; document.head.appendChild(m); }
        const want = 'width=device-width, initial-scale=1, minimum-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover';
        if (m.content !== want) m.content = want;
      }

      // 4. Single-pane messages.
      const narrow = () => cfg.phone && cfg.fixes && window.innerWidth < 700;
      const onMessages = () => location.pathname.toLowerCase().startsWith('/messages');
      let lastState = '';
      function sendState() {
        const s = { type: 'state', messages: onMessages(), chatOpen: root.classList.contains('tc-chat-open'),
                    singlePane: !!document.querySelector('[data-tc="pane"]'),
                    listReady: onMessages() && !root.classList.contains('tc-chat-open') && listReady() };
        const key = JSON.stringify(s);
        if (key !== lastState) { lastState = key; post(s); }
      }
      // The rail's buttons (also present in TikTok's hidden top header).
      const RAIL = '[data-e2e^="nav-"], [data-e2e="tiktok-logo"], [data-e2e^="collapsed-following"], ' +
        '[data-e2e="upload-icon"], [data-e2e="top-dm-icon"], [data-e2e="inbox-icon"], [data-e2e="profile-icon"], [data-e2e="copyright"]';
      // TikTok's own markers only: a guessed list could put the wrong part of a half-loaded page full screen.
      const findList = () => document.querySelector('[data-e2e="dm-new-conversation-list"], [data-e2e="conversation-list"]') ||
        (document.querySelector('[data-e2e="chat-list-item"]')?.parentElement ?? null);
      const findChat = () => document.querySelector('[data-e2e="dm-new-chatbox"], [data-e2e="chatbox"]');
      const isTop = (el) => !el || el === document.body || el === document.documentElement;
      // Highest ancestor of el (inclusive) that doesn't contain other.
      function upTo(el, other) {
        let a = el;
        while (a.parentElement && !isTop(a.parentElement) && !(other && a.parentElement.contains(other))) a = a.parentElement;
        return a;
      }
      // The pane around el: climb while the parent holds no rail button and not the other pane.
      function paneOf(el, other) {
        let a = el;
        while (a.parentElement && !isTop(a.parentElement) && !(other && a.parentElement.contains(other)) &&
               !a.parentElement.querySelector(RAIL)) a = a.parentElement;
        return a;
      }
      const hasComposer = (chat) => !!(chat && chat.querySelector('[contenteditable="true"], textarea'));
      const hasActiveChat = (chat) => !!(chat && (hasComposer(chat) ||
        chat.querySelector('[data-e2e="dm-new-message-list"], [data-e2e="dm-new-chat-nickname"]')));
      let listForced = false, tappedUntil = 0, tapTimer = 0;
      // Recomputed on every layout pass (TikTok re-renders freely); attributes only change when they differ.
      function applyMarks(marks, anc) {
        document.querySelectorAll('[data-tc]').forEach((el) => { if (!marks.has(el)) el.removeAttribute('data-tc'); });
        for (const [el, v] of marks) if (el.getAttribute('data-tc') !== v) el.setAttribute('data-tc', v);
        document.querySelectorAll('[data-tc-anc]').forEach((el) => { if (!anc.has(el)) el.removeAttribute('data-tc-anc'); });
        for (const el of anc) if (!el.hasAttribute('data-tc-anc')) el.setAttribute('data-tc-anc', '');
      }
      function layoutMessages() {
        const marks = new Map(), anc = new Set();
        const list = findList(), chat = findChat();
        let open = false;
        if (list || chat) {
          // Rail pieces: the highest ancestor of each rail button that holds neither the list nor the chat.
          for (const b of document.querySelectorAll(RAIL)) {
            if ((list && b.contains(list)) || (chat && b.contains(chat))) continue;
            let a = b;
            while (a.parentElement && !isTop(a.parentElement) && !(list && a.parentElement.contains(list)) &&
                   !(chat && a.parentElement.contains(chat))) a = a.parentElement;
            if (!isTop(a.parentElement)) marks.set(a, 'side');
          }
        }
        if (list && narrow()) {
          const active = hasActiveChat(chat);
          if (active && tappedUntil) { tappedUntil = 0; clearTimeout(tapTimer); }
          open = !!chat && !listForced && (active || Date.now() < tappedUntil);
          const pane = open ? paneOf(chat, list) : paneOf(list, chat);
          if (chat) marks.set(open ? upTo(list, chat) : upTo(chat, list), 'away');
          marks.set(pane, 'pane');
          markScroller(list);
          for (let a = pane.parentElement; a && a !== document.documentElement; a = a.parentElement) anc.add(a);
          if (!root.style.getPropertyValue('--tc-bg')) {
            const bg = getComputedStyle(document.body).backgroundColor;
            root.style.setProperty('--tc-bg', /rgba\(0, 0, 0, 0\)|transparent/.test(bg) ? '#000' : bg);
          }
        }
        applyMarks(marks, anc);
        root.classList.toggle('tc-msg', !!(list && narrow()));
        root.classList.toggle('tc-chat-open', open);
        if (!open && menu) closeMenu();
        readState();
      }
      // Read receipts only for messages on screen. TokChat hides TikTok's chat behind the list rather than closing it,
      // and TikTok's message list counts a hidden chat as scrolled to the bottom, so it marked new messages read while
      // the list was showing. Its conversation API (found through React) is wrapped: reads wait until the chat shows,
      // and the conversation isn't TikTok's active one while it's hidden (so new messages count as unread).
      let readApi = null, readShown = false;
      // (Single-pane only: with the desktop layout the chat shows beside the list whenever it's there.)
      const chatShown = () => !document.hidden && (!root.classList.contains('tc-msg') || root.classList.contains('tc-chat-open'));
      // The message list component sits just inside the dm-new-message-list element (its rows aren't rendered while
      // the chat is hidden, so the search goes down from there).
      function convApi() {
        const el = document.querySelector('[data-e2e="dm-new-message-list"]');
        if (!el) return null;
        const key = Object.keys(el).find((k) => k.startsWith('__reactFiber$'));
        let f = null;
        const queue = key ? [[el[key], 0]] : [];
        while (queue.length && !f) {
          const [x, d] = queue.shift();
          if (x.memoizedProps && typeof x.memoizedProps === 'object' && 'autoScrollToBottom' in x.memoizedProps) { f = x; break; }
          if (d < 5) for (let c = x.child; c; c = c.sibling) queue.push([c, d + 1]);
        }
        for (let h = f && f.memoizedState, n = 0; h && n < 400; h = h.next, n++) {
          const v = h.memoizedState;
          if (v && typeof v === 'object' && v.current && typeof v.current === 'object' && v.current.conversationApi) return v.current.conversationApi;
        }
        return null;
      }
      let readRetry = 0;
      function readState() {
        let api = null;
        try { api = convApi(); } catch (e) {}
        if (!api || typeof api.markRead !== 'function') {
          // The chat went away (TikTok unmounts it soon after it's hidden): it's no longer the active conversation.
          if (readApi && readShown && readApi.clearAsActive) { try { readApi.clearAsActive(); } catch (e) {} }
          readApi = null; readShown = false;
          return;
        }
        if (!api.__tcMarkRead) {
          const orig = api.markRead;
          api.__tcMarkRead = orig;
          api.markRead = (id) => (chatShown() ? orig(id) : Promise.resolve());
        }
        const shown = chatShown();
        if (api !== readApi && readApi && readShown && readApi.clearAsActive) { try { readApi.clearAsActive(); } catch (e) {} }
        if (api === readApi && shown === readShown && (!shown || api.__tcSeen)) return;
        readApi = api; readShown = shown;
        try {
          if (!shown) {
            api.__tcSeen = false;
            if (api.clearAsActive) api.clearAsActive();
            return;
          }
          // On screen: the newest message is read (a read the page tried while the chat was hidden was held back).
          // TikTok skips it when that message is already marked read, so repeating it sends nothing.
          const rows = document.querySelectorAll('[data-e2e="dm-new-message-list"] [data-index]');
          const last = rows.length ? rows[rows.length - 1].getAttribute('data-index') : null;
          if (!last) { clearTimeout(readRetry); readRetry = setTimeout(readState, 500); return; }
          api.__tcSeen = true;
          if (api.setAsActive) api.setAsActive();
          api.__tcMarkRead(last);
        } catch (e) {}
      }
      document.addEventListener('visibilitychange', () => { readState(); if (!document.hidden) schedule(); });
      // The chat list's scrolling box (padded at the bottom for the floating tab bar). Looked up once per list.
      function markScroller(list) {
        if (list.hasAttribute('data-tc-scroll') || list.querySelector('[data-tc-scroll]')) return;
        const queue = [list];
        for (let n = 0; queue.length && n < 80; n++) {
          const el = queue.shift();
          const oy = getComputedStyle(el).overflowY;
          if ((oy === 'auto' || oy === 'scroll') && el.scrollHeight > el.clientHeight) { el.setAttribute('data-tc-scroll', ''); return; }
          queue.push(...el.children);
        }
      }
      // New messages (sent or received) pop in at the bottom, like iMessage. Not the history loading in.
      let msgList = null, msgObs = null, msgSince = 0;
      function watchMessages() {
        const ml = root.classList.contains('tc-chat-open') ? document.querySelector('[data-e2e="dm-new-message-list"]') : null;
        if (ml === msgList) return;
        if (msgObs) msgObs.disconnect();
        msgList = ml; msgSince = Date.now(); msgObs = null;
        if (!ml) return;
        msgObs = new MutationObserver((muts) => {
          if (Date.now() - msgSince < 1500) return;
          const items = ml.querySelectorAll('[data-e2e="dm-new-chat-item"]'), last = items[items.length - 1];
          if (!last || last.__tcIn) return;
          for (const m of muts) for (const n of m.addedNodes) {
            if (n.nodeType === 1 && (n === last || n.contains(last))) { last.__tcIn = true; popIn(last); return; }
          }
        });
        msgObs.observe(ml, { childList: true, subtree: true });
      }
      function popIn(item) {
        const row = item.querySelector('[class*="DivMessageHorizontalContainer"]');
        const mine = !!row && getComputedStyle(row).flexDirection === 'row-reverse';
        const el = item.firstElementChild || item;
        el.style.transformOrigin = mine ? '100% 100%' : '0 100%';
        el.animate([{ opacity: 0, transform: 'translateY(18px) scale(.92)' }, { opacity: 1, transform: 'none' }],
          { duration: 380, easing: 'cubic-bezier(.2, .95, .25, 1.12)' });
      }
      // Stabilize upward chat scrolling when older history loads:
      // 1. Registered at document-start, this capture listener defers TikTok's scroll handler until touch/momentum
      //    ends (scrollend), so TikTok never fires loadMore() mid-flick (including via its 100ms trailing throttle)
      //    while UIKit's scroll view would overwrite scrollTop.
      // 2. When messages prepend, keep the visible anchor message pinned to its exact viewport offset (avoiding both
      //    double-shifting with overflow-anchor:auto and missing shifts at scrollTop=0 where CSS anchoring is inactive).
      // 3. If a remote fetch still resolves mid-touch and UIKit clobbers scrollTop back, restore the delta on scrollend.
      let activeScroll = null;
      window.addEventListener('scroll', (e) => {
        if (activeScroll && e.target === activeScroll.sc) activeScroll.onScroll(e);
      }, true);
      function findChatScroller(ml) {
        if (!ml) return null;
        const first = ml.firstElementChild;
        if (first) {
          const oy = getComputedStyle(first).overflowY;
          if (oy === 'auto' || oy === 'scroll') return first;
        }
        const q = [...ml.children];
        for (let n = 0; q.length && n < 20; n++) {
          const el = q.shift();
          const oy = getComputedStyle(el).overflowY;
          if (oy === 'auto' || oy === 'scroll') return el;
          q.push(...el.children);
        }
        return first;
      }
      function watchChatScroll() {
        const ml = (!narrow() || root.classList.contains('tc-chat-open'))
          ? document.querySelector('[data-e2e="dm-new-message-list"]') : null;
        const sc = findChatScroller(ml);
        if (activeScroll && activeScroll.sc === sc) return;
        if (activeScroll) { activeScroll.detach(); activeScroll = null; }
        if (!sc) return;
        const desc = Object.getOwnPropertyDescriptor(Element.prototype, 'scrollTop');
        if (!desc || !desc.get || !desc.set) return;
        const getTop = () => desc.get.call(sc);
        const setTop = (v) => desc.set.call(sc, v);
        const firstIdx = () => {
          const el = sc.querySelector('[data-index]');
          return el ? el.getAttribute('data-index') : null;
        };
        const getAnchor = () => {
          const sr = sc.getBoundingClientRect();
          for (const el of sc.querySelectorAll('[data-index]')) {
            const r = el.getBoundingClientRect();
            if (r.bottom > sr.top + 4) return { el, top: r.top - sr.top };
          }
          return { el: null, top: 0 };
        };
        const hasScrollEnd = 'onscrollend' in sc;
        let touching = false, allowSynthetic = false, wantLoad = false, fallbackTimer = 0, bounceTimer = 0;
        let lastFirst = firstIdx(), lastSh = sc.scrollHeight, savedAnchor = getAnchor(), prependGuard = null;
        const updateAnchor = () => {
          const cf = firstIdx();
          if (!cf || cf === lastFirst) { savedAnchor = getAnchor(); lastSh = sc.scrollHeight; }
        };
        const fixPrepend = (cf) => {
          const prev = getTop();
          const delta = sc.scrollHeight - lastSh;
          lastFirst = cf;
          lastSh = sc.scrollHeight;
          let target = prev;
          if (savedAnchor.el && savedAnchor.el.isConnected) {
            const sr = sc.getBoundingClientRect();
            const drift = (savedAnchor.el.getBoundingClientRect().top - sr.top) - savedAnchor.top;
            if (Math.abs(drift) >= 1) { target = prev + drift; setTop(target); }
          }
          if (delta > 250) prependGuard = { delta, at: Date.now(), expectedTop: target, pending: 0 };
        };
        const flushLoad = () => {
          clearTimeout(fallbackTimer); clearTimeout(bounceTimer);
          if (touching) return;
          const top = getTop();
          if (top < 0) { bounceTimer = setTimeout(flushLoad, 80); return; }
          if (prependGuard && prependGuard.pending) {
            const add = prependGuard.pending;
            prependGuard = null;
            setTop(Math.min(sc.scrollHeight - sc.clientHeight, top + add));
            updateAnchor();
            wantLoad = false;
            return;
          }
          if (!wantLoad) return;
          wantLoad = false;
          updateAnchor();
          allowSynthetic = true;
          sc.dispatchEvent(new Event('scroll'));
          allowSynthetic = false;
        };
        const onScroll = (e) => {
          if (allowSynthetic) return;
          const top = getTop();
          if (prependGuard && !prependGuard.pending && Date.now() - prependGuard.at < 600) {
            const drop = prependGuard.expectedTop - top;
            if (prependGuard.delta > 250 && drop > prependGuard.delta * 0.55) {
              prependGuard.pending = prependGuard.delta;
              e.stopImmediatePropagation();
              clearTimeout(fallbackTimer);
              if (!hasScrollEnd && !touching) fallbackTimer = setTimeout(flushLoad, 450);
              return;
            }
          }
          updateAnchor();
          e.stopImmediatePropagation();
          wantLoad = true;
          clearTimeout(fallbackTimer);
          if (!hasScrollEnd && !touching) fallbackTimer = setTimeout(flushLoad, 450);
        };
        const onScrollEnd = () => flushLoad();
        const onTouchStart = () => { touching = true; clearTimeout(fallbackTimer); clearTimeout(bounceTimer); };
        const onTouchEnd = () => {
          touching = false;
          if (!hasScrollEnd && (wantLoad || (prependGuard && prependGuard.pending))) {
            clearTimeout(fallbackTimer);
            fallbackTimer = setTimeout(flushLoad, 450);
          }
        };
        sc.addEventListener('scrollend', onScrollEnd, { passive: true });
        sc.addEventListener('touchstart', onTouchStart, { passive: true });
        sc.addEventListener('touchend', onTouchEnd, { passive: true });
        sc.addEventListener('touchcancel', onTouchEnd, { passive: true });
        Object.defineProperty(sc, 'scrollTop', {
          configurable: true,
          get() { return getTop() + (prependGuard && prependGuard.pending ? prependGuard.pending : 0); },
          set(v) {
            const cf = firstIdx();
            if (lastFirst && cf && cf !== lastFirst) { fixPrepend(cf); return; }
            lastFirst = cf;
            lastSh = sc.scrollHeight;
            setTop(v);
          },
        });
        const mo = new MutationObserver(() => {
          const cf = firstIdx();
          if (lastFirst && cf && cf !== lastFirst) fixPrepend(cf);
          else if (cf) lastFirst = cf;
          updateAnchor();
        });
        mo.observe(sc, { childList: true, subtree: true });
        activeScroll = {
          sc, onScroll,
          detach() {
            clearTimeout(fallbackTimer); clearTimeout(bounceTimer);
            mo.disconnect();
            sc.removeEventListener('scrollend', onScrollEnd);
            sc.removeEventListener('touchstart', onTouchStart);
            sc.removeEventListener('touchend', onTouchEnd);
            sc.removeEventListener('touchcancel', onTouchEnd);
            try { delete sc.scrollTop; } catch (e) {}
          },
        };
      }
      let styleEl = null;
      function ensureStyle() {
        if (styleEl && styleEl.isConnected) return;
        styleEl = document.createElement('style');
        styleEl.id = 'tokchat-style';
        styleEl.textContent = cfg.css || '';
        (document.head || document.documentElement).appendChild(styleEl);
      }
      // TikTok's daily screen-time limit ("Ready to close TikTok?") asks for a passcode that the same dialog prints.
      // TokChat has no feeds to limit, so it enters the code and goes back to the page, out of sight.
      let limitAt = 0;
      function passLimit() {
        if (Date.now() - limitAt < 1500) return;
        for (const inp of document.querySelectorAll('input')) {
          if (inp.closest('[data-tc="pane"], #tcm')) continue;
          let box = inp, code = '';
          for (let i = 0; i < 10 && box.parentElement && !code; i++) {
            box = box.parentElement;
            const t = box.textContent || '';
            if (t.length > 3000) break;
            const m = /passcode\D{0,16}?(\d{4,8})/i.exec(t);
            if (m) code = m[1];
          }
          if (!code) continue;
          limitAt = Date.now();
          const dialog = inp.closest('[role="dialog"], [class*="Modal"], [class*="modal"]') || box;
          dialog.classList.add('tc-limit');
          const setValue = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
          inp.focus({ preventScroll: true });
          setValue.call(inp, code);
          inp.dispatchEvent(new Event('input', { bubbles: true }));
          inp.dispatchEvent(new Event('change', { bubbles: true }));
          let tries = 0;
          const press = () => {
            let scope = dialog, btn = null;
            for (let i = 0; i < 4 && scope && !btn; i++, scope = scope.parentElement) {
              btn = [...scope.querySelectorAll('button, [role="button"]')].find((b) =>
                /return|continue|unlock|confirm|^ok$/i.test((b.textContent || '').trim()) && !b.disabled && b.getAttribute('aria-disabled') !== 'true');
            }
            if (btn) {
              btn.click(); inp.blur(); post({ type: 'limitPassed' });
              setTimeout(() => { dialog.classList.remove('tc-limit'); schedule(); }, 600);
              return;
            }
            if (++tries < 12) setTimeout(press, 150);
            else dialog.classList.remove('tc-limit');
          };
          setTimeout(press, 120);
          return;
        }
      }

      function layout() {
        ensureStyle();
        passLimit();
        setViewport();
        root.classList.toggle('tc-phone', !!cfg.phone);
        root.classList.toggle('tc-feed', isFeedNow());
        root.classList.toggle('tc-narrow', narrow());
        const msg = onMessages();
        root.classList.toggle('tc-hide-nav', !msg);
        if (msg) { restoreChat(); layoutMessages(); watchMessages(); watchChatScroll(); fillPeople(); sendConversations(); }
        else { applyMarks(new Map(), new Set()); root.classList.remove('tc-msg', 'tc-chat-open'); tappedUntil = 0; clearTimeout(tapTimer); listForced = false; watchChatScroll(); }
        sendState();
      }
      // Opening a chat from the list (not a row's ⋯ menu or empty space around rows).
      window.addEventListener('click', (e) => {
        const t = e.target;
        if (!t || !t.closest || !root.classList.contains('tc-msg') || root.classList.contains('tc-chat-open')) return;
        const list = findList();
        if (!list || !list.contains(t)) return;
        const menu = t.closest('button, [role="button"], [aria-haspopup], [class*="More"], [class*="Menu"]');
        if (menu && list.contains(menu) && menu !== list) return;
        const row = t.closest('[data-e2e="dm-new-conversation-item"]');
        if (!row) return;
        openConvId = row.id; openConvKey = row.getAttribute('data-conv-id') || '';
        restoreConvId = ''; restoreConvKey = '';
        if (holding) return;
        // The app pictures the list first (to slide the chat in over it), then says go; the list stays until then.
        holding = true; listForced = true; tappedUntil = 0; clearTimeout(tapTimer);
        post({ type: 'opening' });
        holdTimer = setTimeout(go, 700);
      }, true);
      let holding = false, holdTimer = 0;
      function go() {
        if (!holding) return;
        holding = false; clearTimeout(holdTimer);
        listForced = false; openedAt = Date.now();
        tappedUntil = Date.now() + 3000;
        clearTimeout(tapTimer);
        tapTimer = setTimeout(schedule, 3050);
        schedule();
      }
      // TikTok focuses the message box when a chat opens, which brings up the keyboard over the chat. Like Messages,
      // the keyboard waits for a tap on the box (or a reply, which focuses it through focusEditor).
      let openedAt = 0, ownFocus = 0, boxTouched = 0;
      document.addEventListener('touchstart', (e) => {
        if (e.target.closest && e.target.closest('[data-e2e="message-input-area"], [data-e2e="dm-new-chat-bottom"]')) boxTouched = Date.now();
      }, true);
      document.addEventListener('focusin', (e) => {
        const now = Date.now();
        if (now - openedAt > 2500 || now - ownFocus < 400 || now - boxTouched < 1500) return;
        if (e.target.closest && e.target.closest('[data-e2e="dm-new-input-editor"], [contenteditable="true"]')) e.target.blur();
      }, true);
      function focusEditor(ed) {
        ownFocus = Date.now();
        ed.focus();
      }

      // Reply from the video player: the message whose video was opened, in the open chat.
      // (Noted on pointerdown too: a video link's click is stopped by the link catcher, which also notes it.)
      const onChatItem = (e) => {
        const it = e.target && e.target.closest && e.target.closest('[data-e2e="dm-new-chat-item"]');
        if (it) { lastChatItem = it; lastChatItemKey = it.id || ''; lastChatItemAt = Date.now(); }
      };
      window.addEventListener('pointerdown', onChatItem, true);
      window.addEventListener('click', onChatItem, true);
      const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
      const editorText = (ed) => (ed.isContentEditable ? ed.innerText : ed.value || '').replace(/\u200b/g, '').trim();
      function replyInfo() {
        const chat = findChat();
        const open = root.classList.contains('tc-chat-open') || (!narrow() && chat && chat.getBoundingClientRect().width > 0);
        if (!chat || !open) return null;
        const name = (document.querySelector('[data-e2e="dm-new-chat-nickname"]') || {}).innerText || '';
        const quoted = !!(lastChatItem && lastChatItem.isConnected && Date.now() - lastChatItemAt < 8000);
        return { name: name.trim(), quoted };
      }
      // Types the reply into TikTok's composer (as a reply to that message when quote is set) and sends it.
      // Sends only into an empty composer, and only reports 'sent' once the composer has emptied.
      const findEditor = (chat) => {
        const host = document.querySelector('[data-e2e="dm-new-input-editor"]') || (chat && chat.querySelector('[data-e2e="message-input-area"]'));
        return host && (host.isContentEditable || host.tagName === 'TEXTAREA' ? host : host.querySelector('[contenteditable="true"], textarea'));
      };
      async function reply(text, quote) {
        let chat = findChat();
        // The chat can be closed by the time the reply is sent (the page was stepped back from the video): reopen it.
        if ((!chat || !findEditor(chat)) && (restoreConvId || openConvId || restoreConvKey || openConvKey)) {
          openConversation(restoreConvId || openConvId, restoreConvKey || openConvKey);
          restoreConvId = ''; restoreConvKey = '';
          for (let i = 0; i < 40 && !((chat = findChat()) && findEditor(chat)); i++) await sleep(150);
        }
        if (!chat) return 'no-chat';
        let item = lastChatItem && lastChatItem.isConnected ? lastChatItem : null;
        if (!item && lastChatItemKey) item = document.getElementById(lastChatItemKey);
        if (quote && item) {
          const b = item.querySelector('[data-e2e="dm-new-reply-btn"]');
          if (b) { b.click(); await sleep(300); }
        }
        const ed = findEditor(chat);
        if (!ed) return 'no-editor';
        focusEditor(ed);
        if (ed.isContentEditable) {
          const r = document.createRange(); r.selectNodeContents(ed); r.collapse(false);
          const sel = getSelection(); sel.removeAllRanges(); sel.addRange(r);
        }
        const before = editorText(ed);
        document.execCommand('insertText', false, before ? ' ' + text : text);
        await sleep(250);
        if (!editorText(ed).includes(text.trim())) return 'no-editor';
        if (before) return 'typed';  // a draft was already there: leave both for the user to send
        const bottom = document.querySelector('[data-e2e="dm-new-chat-bottom"]') || chat;
        const send = bottom.querySelector('[data-e2e*="send" i], [aria-label*="send" i], button[type="submit"]');
        if (send) send.click();
        else ed.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true }));
        for (let i = 0; i < 10; i++) { await sleep(150); if (!editorText(ed)) return 'sent'; }
        return 'typed';
      }
      function openConversation(id, convKey) {
        let row = id && document.getElementById(id);
        if (!row && convKey) {
          row = [...document.querySelectorAll('[data-e2e="dm-new-conversation-item"]')]
            .find((r) => r.getAttribute('data-conv-id') === convKey) || null;
        }
        if (!row) return false;
        openConvId = row.id || id || '';
        openConvKey = row.getAttribute('data-conv-id') || convKey || '';
        row.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window }));
        return true;
      }
      // Who each conversation is with (name + a 96px copy of the picture), kept in this origin's localStorage.
      // On a fresh load TikTok draws the chat rows before it knows who they are (and only learns it when a chat is
      // opened), so remembered names and pictures are filled into rows that are still blank.
      const PEOPLE_KEY = 'tokchat.people.v1';
      let people = {};
      try { people = JSON.parse(localStorage.getItem(PEOPLE_KEY) || '{}') || {}; } catch (e) {}
      let saveTimer = 0;
      const savePeople = () => {
        clearTimeout(saveTimer);
        saveTimer = setTimeout(() => {
          const ids = Object.keys(people);
          if (ids.length > 300) ids.sort((a, b) => (people[a].at || 0) - (people[b].at || 0)).slice(0, ids.length - 300).forEach((k) => delete people[k]);
          try { localStorage.setItem(PEOPLE_KEY, JSON.stringify(people)); } catch (e) {}
        }, 800);
      };
      const loadingAvatar = new Set();
      async function avatarCopy(src) {
        const r = await fetch(src, { mode: 'cors', credentials: 'omit' });
        if (!r.ok) throw new Error('avatar ' + r.status);
        const bmp = await createImageBitmap(await r.blob());
        const c = document.createElement('canvas'); c.width = c.height = 96;
        const side = Math.min(bmp.width, bmp.height);
        c.getContext('2d').drawImage(bmp, (bmp.width - side) / 2, (bmp.height - side) / 2, side, side, 0, 0, 96, 96);
        return c.toDataURL('image/jpeg', 0.82);
      }
      const realAvatar = (el) => {
        const img = el && el.querySelector('img');
        return img && /^https:/.test(img.currentSrc || img.src) && img.naturalWidth > 0 ? (img.currentSrc || img.src) : '';
      };
      function remember(id, name, src) {
        if (!id) return;
        const p = people[id] || (people[id] = {});
        if (name && p.name !== name) { p.name = name; p.at = Date.now(); savePeople(); }
        if (src && p.src !== src && !loadingAvatar.has(id)) {
          loadingAvatar.add(id);
          avatarCopy(src).then((d) => { p.avatar = d; p.src = src; p.at = Date.now(); savePeople(); fillPeople(); })
            .catch(() => {}).finally(() => loadingAvatar.delete(id));
        }
      }
      let openConvId = '', openConvKey = '', restoreConvId = '', restoreConvKey = '', restoreUntil = 0, restoreTryAt = 0;
      // Back from a video: reopen the chat it was opened from, once the rebuilt list has that row.
      function restoreChat() {
        if (!restoreConvId && !restoreConvKey) return;
        const now = Date.now();
        if (now > restoreUntil) { restoreConvId = ''; restoreConvKey = ''; return; }
        if (!onMessages()) return;
        if (hasActiveChat(findChat())) { restoreConvId = ''; restoreConvKey = ''; return; }
        if (now - restoreTryAt < 400) return;
        if (openConversation(restoreConvId, restoreConvKey)) {
          restoreTryAt = now;
          restoreConvId = ''; restoreConvKey = '';
        }
      }
      const textOf = (el) => (el ? (el.textContent || '').trim() : '');
      function fillPeople() {
        for (const row of document.querySelectorAll('[data-e2e="dm-new-conversation-item"]')) {
          const id = row.id, p = people[id] || {};
          const nameEl = row.querySelector('[data-e2e="dm-new-conversation-nickname"]');
          const avEl = row.querySelector('[data-e2e="dm-new-conversation-avatar"]');
          const name = textOf(nameEl), src = realAvatar(avEl);
          if (name || src) remember(id, name, src);
          if (nameEl) {
            const want = !name && p.name ? p.name : null;
            if (want) { if (nameEl.getAttribute('data-tc-name') !== want) nameEl.setAttribute('data-tc-name', want); }
            else if (nameEl.hasAttribute('data-tc-name')) nameEl.removeAttribute('data-tc-name');
          }
          if (avEl) {
            const want = !src && p.avatar ? 'url("' + p.avatar + '")' : null;
            if (want) {
              if (!avEl.hasAttribute('data-tc-avt')) avEl.setAttribute('data-tc-avt', '');
              if (avEl.style.getPropertyValue('--tc-avt') !== want) avEl.style.setProperty('--tc-avt', want);
            } else if (avEl.hasAttribute('data-tc-avt')) { avEl.removeAttribute('data-tc-avt'); avEl.style.removeProperty('--tc-avt'); }
          }
        }
        // An open chat's header names who it's with: learned for the row that was tapped to open it.
        if (openConvId && root.classList.contains('tc-chat-open')) {
          const hn = textOf(document.querySelector('[data-e2e="dm-new-chat-nickname"]'));
          const ha = realAvatar(document.querySelector('[data-e2e="top-chat-avatar"]'));
          if (hn || ha) remember(openConvId, hn, ha);
        }
      }
      // Rows that show who they're with, real or remembered (the chat list is ready to be pictured).
      const listReady = () => {
        const rows = [...document.querySelectorAll('[data-e2e="dm-new-conversation-item"]')];
        return rows.length > 0 && rows.some((r) => textOf(r.querySelector('[data-e2e="dm-new-conversation-nickname"]')) ||
          r.querySelector('[data-tc-name]'));
      };

      // The conversation list, for message notifications: id, name, last-message line and time of each row shown.
      let lastConvs = '';
      function sendConversations() {
        const rows = document.querySelectorAll('[data-e2e="dm-new-conversation-item"]');
        if (!rows.length) return;
        // Text nodes, not innerText: the list is display:none behind an open chat, where innerText loses its lines.
        const texts = (el) => {
          const out = [], w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
          for (let n = w.nextNode(); n; n = w.nextNode()) { const t = n.nodeValue.trim(); if (t && t !== '·') out.push(t); }
          return out;
        };
        const items = [...rows].map((row) => {
          const nameEl = row.querySelector('[data-e2e="dm-new-conversation-nickname"]');
          const name = nameEl ? texts(nameEl).join(' ') : '';
          const parts = texts(row);
          if (name && parts[0] === texts(nameEl)[0]) parts.splice(0, texts(nameEl).length);
          if (parts.length > 1) parts.pop();  // the time ("08:10", "11/24/2026"), which also changes by itself
          return { id: row.id || name, name: name || (people[row.id] || {}).name || '', preview: parts.join(' ') };
        }).filter((c) => c.id);
        const key = JSON.stringify(items);
        if (key === lastConvs) return;
        lastConvs = key;
        post({ type: 'convs', items });
      }

      // iOS turns the first tap into a hover when the page reveals something on hover (TikTok's ⋯ on each chat row),
      // and the click only comes on a second tap. In the chat list, hover events are kept from the page; in the
      // list or chat pane, a tap that still produced no click is clicked for.
      const inList = (el) => { const l = root.classList.contains('tc-msg') && findList(); return !!(l && el && l.contains(el)); };
      for (const ev of ['mouseover', 'mouseenter', 'pointerover', 'pointerenter']) {
        window.addEventListener(ev, (e) => { if (inList(e.target)) e.stopImmediatePropagation(); }, true);
      }
      let tap = null;
      window.addEventListener('touchstart', (e) => {
        const t = e.touches[0];
        tap = e.touches.length === 1 ? { x: t.clientX, y: t.clientY, el: e.target, at: Date.now(), moved: false } : null;
      }, { capture: true, passive: true });
      window.addEventListener('touchmove', (e) => {
        const t = e.touches[0];
        if (tap && t && Math.hypot(t.clientX - tap.x, t.clientY - tap.y) > 10) tap.moved = true;
      }, { capture: true, passive: true });
      window.addEventListener('touchend', () => {
        const t = tap; tap = null;
        if (!t || t.moved || Date.now() - t.at > 600 || !(t.el instanceof Element)) return;
        if (!t.el.closest('[data-tc="pane"]') || t.el.closest('input, textarea, [contenteditable="true"], video')) return;
        let clicked = false;
        const saw = () => { clicked = true; };
        window.addEventListener('click', saw, true);
        setTimeout(() => {
          window.removeEventListener('click', saw, true);
          if (!clicked && t.el.isConnected) {
            t.el.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window, clientX: t.x, clientY: t.y }));
          }
        }, 400);
      }, { capture: true, passive: true });

      // Swipe a message right to reply to it (TikTok's own reply button, which the desktop page shows on hover).
      // The message follows the finger with a reply arrow beside it; past the threshold, letting go starts the reply
      // and puts the cursor in the message box.
      const SWIPE_AT = 64;
      let sw = null, swIcon = null;
      const swipeItem = (el) => root.classList.contains('tc-chat-open') || !narrow()
        ? el && el.closest && el.closest('[data-e2e="dm-new-chat-item"]') : null;
      const swipeIcon = () => {
        if (swIcon && swIcon.isConnected) return swIcon;
        swIcon = document.createElement('div');
        swIcon.id = 'tokchat-swipe';
        swIcon.innerHTML = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" ' +
          'stroke-linecap="round" stroke-linejoin="round"><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></svg>';
        swIcon.style.cssText = 'position:fixed;z-index:2147483647;width:32px;height:32px;margin:-16px 0 0 -16px;border-radius:50%;' +
          'display:none;align-items:center;justify-content:center;color:#fff;background:rgba(120,120,128,.45);pointer-events:none;' +
          'transition:transform .12s, background-color .12s';
        document.body.appendChild(swIcon);
        return swIcon;
      };
      const swipeEnd = (fire) => {
        const s = sw; sw = null;
        if (!s || !s.on) return;
        const c = s.content;
        c.style.transition = 'transform .2s ease-out'; c.style.transform = '';
        setTimeout(() => { c.style.transition = ''; c.style.willChange = ''; }, 220);
        if (swIcon) swIcon.style.display = 'none';
        if (!fire) return;
        const b = s.item.querySelector('[data-e2e="dm-new-reply-btn"]');
        if (!b) return;
        b.click();
        // Still inside the touch's user gesture, so iOS brings up the keyboard.
        const ed = findEditor(findChat());
        if (ed) {
          focusEditor(ed);
          if (ed.isContentEditable) {
            const r = document.createRange(); r.selectNodeContents(ed); r.collapse(false);
            const sel = getSelection(); sel.removeAllRanges(); sel.addRange(r);
          }
        }
      };
      window.addEventListener('touchstart', (e) => {
        swipeEnd(false);
        // A touch at the left edge is the app's swipe back, not a reply.
        const it = e.touches.length === 1 && e.touches[0].clientX > 28 ? swipeItem(e.target) : null;
        if (!it || e.target.closest('input, textarea, [contenteditable="true"], video')) return;
        const t = e.touches[0];
        sw = { item: it, x: t.clientX, y: t.clientY, on: false, dx: 0,
               content: it.firstElementChild || it };
      }, { capture: true, passive: true });
      window.addEventListener('touchmove', (e) => {
        if (!sw) return;
        const t = e.touches[0];
        if (!t || e.touches.length > 1) { swipeEnd(false); return; }
        const dx = t.clientX - sw.x, dy = t.clientY - sw.y;
        if (!sw.on) {
          if (Math.abs(dy) > 10 && Math.abs(dy) >= Math.abs(dx)) { sw = null; return; }  // scrolling the chat
          // Mostly sideways from the start: keep the chat from scrolling while it's decided.
          if (dx < 10 || dx < Math.abs(dy) * 1.4) { if (dx > Math.abs(dy)) e.preventDefault(); return; }
          sw.on = true;
          sw.content.style.willChange = 'transform';
        }
        e.preventDefault();
        sw.dx = Math.max(0, dx);
        const shift = sw.dx < SWIPE_AT ? sw.dx : SWIPE_AT + (sw.dx - SWIPE_AT) * 0.25;
        sw.content.style.transform = 'translateX(' + shift.toFixed(1) + 'px)';
        const bubble = sw.item.querySelector('[class*="DivMessageHorizontalContainer"]') || sw.item;
        const r = bubble.getBoundingClientRect(), icon = swipeIcon(), ready = sw.dx >= SWIPE_AT;
        icon.style.display = 'flex';
        icon.style.left = Math.max(22, Math.min(shift - 6, SWIPE_AT - 10)) + 'px';
        icon.style.top = (r.top + r.height / 2) + 'px';
        icon.style.opacity = Math.min(1, sw.dx / SWIPE_AT).toFixed(2);
        icon.style.transform = ready ? 'scale(1.12)' : 'scale(' + (0.6 + 0.4 * Math.min(1, sw.dx / SWIPE_AT)).toFixed(2) + ')';
        icon.style.backgroundColor = ready ? 'rgba(254,44,85,.9)' : 'rgba(120,120,128,.45)';
        if (ready && !sw.buzzed) { sw.buzzed = true; post({ type: 'haptic' }); }
        if (!ready) sw.buzzed = false;
      }, { capture: true, passive: false });
      window.addEventListener('touchend', () => { swipeEnd(!!(sw && sw.on && sw.dx >= SWIPE_AT)); }, { capture: true, passive: true });
      window.addEventListener('touchcancel', () => swipeEnd(false), { capture: true, passive: true });

      // Press and hold a message: an iMessage-style menu instead of iOS's text selection. The message lifts over the
      // blurred chat with a row of reactions above it and Reply / Copy / Delete below. TikTok's own (hidden) hover
      // buttons do the work, so reacting, deleting and reporting go through the page as a click on them would.
      const PRESS_MS = 420;
      const EMOJI = ['❤️', '😂', '😡', '😭', '👍', '🤔', '🎉', '🤗', '😳', '😱', '🤪', '🙈'];
      const ICON = {
        reply: '<path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/>',
        copy: '<rect x="9" y="9" width="12" height="12" rx="2.5"/><path d="M5 15H4.5A1.5 1.5 0 0 1 3 13.5v-9A1.5 1.5 0 0 1 4.5 3h9A1.5 1.5 0 0 1 15 4.5V5"/>',
        link: '<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7"/><path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/>',
        trash: '<path d="M3 6h18"/><path d="M8 6V4h8v2"/><path d="M19 6l-1 14H6L5 6"/>',
        flag: '<path d="M4 22V4"/><path d="M4 4h13l-2 4.5L17 13H4"/>',
      };
      // The menu's taps act on touchend: on iOS the first tap on a page that reacts to hover can become a hover with no
      // click, and touchend is a user gesture (so Reply can bring up the keyboard). Clicks still work without touch.
      const tapOn = (el, fn) => {
        // Not preventDefault on touchend: WebKit then no longer counts the tap as one that may show the keyboard. The
        // click that may follow is ignored instead.
        let t0 = null, done = 0;
        el.addEventListener('touchstart', (e) => { const t = e.touches[0]; t0 = e.touches.length === 1 ? { x: t.clientX, y: t.clientY } : null; }, { passive: true });
        el.addEventListener('touchmove', (e) => { const t = e.touches[0]; if (t0 && t && Math.hypot(t.clientX - t0.x, t.clientY - t0.y) > 10) t0 = null; }, { passive: true });
        el.addEventListener('touchend', (e) => {
          if (!t0) return;
          t0 = null; done = Date.now();
          const p = e.changedTouches[0];
          fn(e, document.elementFromPoint(p.clientX, p.clientY) || e.target);
        }, { passive: true });
        el.addEventListener('click', (e) => { if (Date.now() - done > 800) fn(e, e.target); });
      };
      const svg = (k) => '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' + ICON[k] + '</svg>';
      let press = null, menu = null;
      const msgBubble = (item) => {
        const b = item.querySelector('[data-e2e="dm-new-message-text"], [data-e2e="dm-new-shared-video"]');
        if (b) return b;
        const row = item.querySelector('[class*="DivMessageHorizontalContainer"]');
        if (!row) return item;
        const kids = [...row.children].filter((k) => k.tagName !== 'A' && !k.matches('[data-e2e="dm-warning"], [class*="DivActions"]') &&
          k.getBoundingClientRect().width > 0);
        return (kids[0] && (kids[0].firstElementChild || kids[0])) || row;
      };
      const isMine = (item) => {
        const row = item.querySelector('[class*="DivMessageHorizontalContainer"]');
        return !!row && getComputedStyle(row).flexDirection === 'row-reverse';
      };
      const msgText = (item) => {
        const t = item.querySelector('[data-e2e="dm-new-message-text"]');
        return t ? (t.innerText || t.textContent || '').trim() : '';
      };
      const msgLink = (item) => {
        const a = item.querySelector('[data-e2e="dm-new-shared-video"] a[href], a[href*="/video/"], a[href*="/photo/"]');
        return a ? a.href : '';
      };
      const stripClone = (el) => {
        for (const n of [el, ...el.querySelectorAll('*')]) { n.removeAttribute('id'); n.removeAttribute('data-e2e'); n.removeAttribute('data-tc'); }
        return el;
      };
      function closeMenu(then) {
        const m = menu; menu = null;
        if (!m) { if (then) then(); return; }
        m.el.classList.remove('tcm-on');
        m.lift.style.transform = 'translate(0px, 0px) scale(1)';
        setTimeout(() => { m.bubble.style.visibility = m.vis; m.el.remove(); }, 300);
        if (then) then();
      }
      // Works a TikTok hover button: its popover stays out of sight while the menu item is picked from it.
      const viaPopover = (btn, pick) => {
        if (!btn) return;
        root.classList.add('tc-ghost');
        btn.click();
        let tries = 0;
        const step = () => {
          const target = pick();
          if (target) { target.click(); setTimeout(() => root.classList.remove('tc-ghost'), 350); return; }
          if (++tries < 20) { setTimeout(step, 60); return; }
          document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true }));
          root.classList.remove('tc-ghost');
        };
        setTimeout(step, 60);
      };
      function confirmAlert(m, title, text, label, act) {
        m.lift.style.opacity = '0';
        m.react.remove(); m.acts.remove();
        const a = document.createElement('div');
        a.className = 'tcm-alert tcm-glass';
        a.innerHTML = '<p><b></b><span></span></p><div><button data-k="no">Cancel</button><button class="tcm-red" data-k="yes"></button></div>';
        a.querySelector('b').textContent = title; a.querySelector('span').textContent = text;
        a.querySelector('.tcm-red').textContent = label;
        tapOn(a, (e, t) => {
          const k = t.closest('button') && t.closest('button').dataset.k;
          if (!k) return;
          e.stopPropagation();
          closeMenu(k === 'yes' ? act : null);
        });
        m.el.appendChild(a);
      }
      function openMenu(item) {
        closeMenu();
        swipeEnd(false); sw = null; tap = null;
        const bubble = msgBubble(item);
        const r = bubble.getBoundingClientRect();
        if (r.width < 4 || r.height < 4) return;
        post({ type: 'haptic', style: 'medium' });
        const mine = isMine(item), text = msgText(item), link = msgLink(item);
        const el = document.createElement('div');
        el.id = 'tcm';
        el.innerHTML = '<div class="tcm-back"></div>';
        const lift = document.createElement('div');
        lift.className = 'tcm-msg';
        const clone = stripClone(bubble.cloneNode(true));
        clone.style.margin = '0'; clone.style.width = r.width + 'px'; clone.style.transform = 'none';
        lift.appendChild(clone);
        const react = document.createElement('div');
        react.className = 'tcm-react tcm-glass';
        const fill = (all) => {
          react.classList.toggle('tcm-all', all);
          react.innerHTML = (all ? EMOJI : EMOJI.slice(0, 6)).map((e) => '<button data-e="' + e + '">' + e + '</button>').join('') +
            (all ? '' : '<button class="tcm-more" data-more="1">+</button>');
        };
        fill(false);
        const acts = document.createElement('div');
        acts.className = 'tcm-acts tcm-glass';
        const items = [['reply', 'Reply', 'reply']];
        if (text) items.push(['copy', 'Copy', 'copy']);
        else if (link) items.push(['link', 'Copy Link', 'link']);
        items.push(['delete', 'Delete', 'trash', true]);
        if (!mine && item.querySelector('[data-e2e="dm-new-more-btn"]')) items.push(['report', 'Report', 'flag', true]);
        acts.innerHTML = items.map(([k, label, icon, red]) =>
          '<button data-a="' + k + '"' + (red ? ' class="tcm-red"' : '') + '><span>' + label + '</span>' + svg(icon) + '</button>').join('');
        el.append(lift, react, acts);
        document.body.appendChild(el);

        // Layout: reactions above the message, actions below, all on screen (the message moves to make room).
        const vw = innerWidth, vh = innerHeight, gap = 10, top0 = 10, bottom0 = vh - 44;
        const rh = 52, ah = items.length * 46;
        const h = Math.min(r.height, Math.max(60, bottom0 - top0 - rh - ah - 2 * gap));
        const top = Math.max(top0 + rh + gap, Math.min(r.top, bottom0 - ah - gap - h));
        lift.style.left = r.left + 'px'; lift.style.top = r.top + 'px';
        lift.style.width = r.width + 'px'; lift.style.height = h + 'px';
        lift.style.transformOrigin = (mine ? '100%' : '0%') + ' 50%';
        lift.style.transform = 'translate(0px, 0px) scale(1)';
        const side = (box, w) => {
          const x = mine ? Math.min(vw - 8, r.right) - w : Math.max(8, r.left);
          box.style.left = Math.max(8, Math.min(vw - 8 - w, x)) + 'px';
          box.style.transformOrigin = (mine ? '100%' : '0%') + ' 100%';
        };
        const placeReact = () => {
          side(react, react.offsetWidth);
          react.style.top = (top - gap - react.offsetHeight) + 'px';
        };
        placeReact();
        side(acts, 250);
        acts.style.top = (top + h + gap) + 'px';
        acts.style.transformOrigin = (mine ? '100%' : '0%') + ' 0%';
        const vis = bubble.style.visibility;
        bubble.style.visibility = 'hidden';
        menu = { el, item, bubble, vis, lift, react, acts };
        requestAnimationFrame(() => requestAnimationFrame(() => {
          el.classList.add('tcm-on');
          lift.style.transform = 'translate(0px, ' + (top - r.top).toFixed(1) + 'px) scale(1.03)';
        }));

        tapOn(el.querySelector('.tcm-back'), () => closeMenu());
        tapOn(react, (e, t) => {
          const b = t.closest('button');
          if (!b) return;
          if (b.dataset.more) { fill(true); placeReact(); return; }
          const emoji = b.dataset.e;
          closeMenu(() => viaPopover(item.querySelector('[data-e2e="dm-new-reaction-btn"]'), () =>
            [...document.querySelectorAll('[class*="DivReactionPanel"] [class*="SpanReactionPanelEmoji"]')]
              .find((s) => (s.textContent || '').trim() === emoji)));
          post({ type: 'haptic' });
        });
        tapOn(acts, (e, t) => {
          const b = t.closest('button');
          if (!b) return;
          const a = b.dataset.a;
          if (a === 'reply') {
            // Synchronous, inside the tap: iOS only brings up the keyboard for a focus during a user gesture.
            const rb = item.querySelector('[data-e2e="dm-new-reply-btn"]');
            closeMenu();
            if (rb) rb.click();
            const ed = findEditor(findChat());
            if (ed) {
              focusEditor(ed);
              if (ed.isContentEditable) {
                const rg = document.createRange(); rg.selectNodeContents(ed); rg.collapse(false);
                const sel = getSelection(); sel.removeAllRanges(); sel.addRange(rg);
              }
            }
          } else if (a === 'copy' || a === 'link') {
            post({ type: 'copy', text: a === 'copy' ? text : link, what: a === 'copy' ? 'Copied' : 'Link copied' });
            closeMenu();
          } else if (a === 'delete') {
            confirmAlert(menu, 'Delete message?', 'TikTok removes it from this chat.', 'Delete', () =>
              viaPopover(item.querySelector('[data-e2e="dm-new-more-btn"]'), () => document.querySelector('[data-e2e="dm-new-delete-msg-btn"]')));
          } else if (a === 'report') {
            closeMenu(() => viaPopover(item.querySelector('[data-e2e="dm-new-more-btn"]'), () => document.querySelector('[data-e2e="dm-new-report-msg-btn"]')));
          }
        });
      }
      window.addEventListener('touchstart', (e) => {
        if (press) { clearTimeout(press.timer); press = null; }
        if (menu || e.touches.length !== 1 || !root.classList.contains('tc-chat-open')) return;
        const t = e.touches[0];
        if (t.clientX <= 28) return;
        const item = e.target.closest && e.target.closest('[data-e2e="dm-new-chat-item"]');
        if (!item || e.target.closest('input, textarea, [contenteditable="true"], video')) return;
        press = { x: t.clientX, y: t.clientY, item, fired: false };
        press.timer = setTimeout(() => { if (press) { press.fired = true; openMenu(press.item); } }, PRESS_MS);
      }, { capture: true, passive: true });
      window.addEventListener('touchmove', (e) => {
        const t = e.touches[0];
        if (press && !press.fired && t && Math.hypot(t.clientX - press.x, t.clientY - press.y) > 10) { clearTimeout(press.timer); press = null; }
      }, { capture: true, passive: true });
      const pressEnd = (e) => {
        if (!press) return;
        clearTimeout(press.timer);
        if (press.fired && e.cancelable) e.preventDefault();  // no click (a video opening) when the finger lifts
        press = null;
      };
      window.addEventListener('touchend', pressEnd, { capture: true, passive: false });
      window.addEventListener('touchcancel', pressEnd, { capture: true, passive: false });
      document.addEventListener('contextmenu', (e) => {
        if (e.target.closest && e.target.closest('[data-e2e="dm-new-message-list"], #tcm')) e.preventDefault();
      }, true);
      // The chat changing under the menu (closed, another chat, the app going away) takes the menu with it.
      document.addEventListener('visibilitychange', () => { if (document.hidden) closeMenu(); });

      let queued = false;
      const stats = { passes: 0, ms: 0, max: 0 };
      // requestAnimationFrame doesn't run while the app is in the background, where new messages still need noticing.
      const schedule = () => {
        if (queued) return;
        queued = true;
        const run = () => { queued = false; const t0 = performance.now(); layout(); const d = performance.now() - t0; stats.passes++; stats.ms += d; if (d > stats.max) stats.max = d; };
        if (document.hidden) setTimeout(run, 100); else requestAnimationFrame(run);
      };
      // Changes inside an open chat's message history (thousands while it loads) never affect the layout.
      new MutationObserver((muts) => {
        for (const m of muts) {
          const t = m.target;
          if (!(t.closest && t.closest('[data-e2e="dm-new-message-list"]'))) { schedule(); return; }
        }
      }).observe(document, { childList: true, subtree: true });
      // Main-thread stalls (for diagnostics): a 100 ms timer that fires late means the page was busy.
      const stalls = { count: 0, longest: 0, total: 0, recent: [] };
      let tick = performance.now();
      setInterval(() => {
        const now = performance.now(), late = now - tick - 100;
        tick = now;
        if (late > 200 && !document.hidden) {
          stalls.count++; stalls.total += late; if (late > stalls.longest) stalls.longest = late;
          stalls.recent.push(Math.round(now / 1000) + 's:' + Math.round(late) + 'ms'); if (stalls.recent.length > 12) stalls.recent.shift();
        }
      }, 100);
      window.addEventListener('resize', schedule);
      for (const fn of ['pushState', 'replaceState']) {
        const orig = history[fn];
        history[fn] = function (state, title, url) {
          // TikTok opens a shared video by navigating to its page. The app plays it in the player and steps the page
          // back, which rebuilds the messages page with no chat open: remember which chat to reopen.
          try {
            if (url != null && kind(String(url)) === 'video' && root.classList.contains('tc-chat-open') && (openConvId || openConvKey)) {
              restoreConvId = openConvId; restoreConvKey = openConvKey; restoreUntil = Date.now() + 180000;
              tappedUntil = 0; clearTimeout(tapTimer);
            }
          } catch (e) {}
          const r = orig.apply(this, arguments); schedule(); return r;
        };
      }
      window.addEventListener('popstate', schedule);
      document.addEventListener('DOMContentLoaded', schedule);

      // 5. Page outline for layout tuning (Settings > Copy page diagnostics).
      function diag() {
        const out = [];
        out.push('url ' + location.href);
        out.push('viewport ' + innerWidth + 'x' + innerHeight + ' dpr ' + devicePixelRatio + ' cfg ' + JSON.stringify(cfg));
        out.push('classes ' + root.className);
        const L = findList(), C = findChat();
        out.push('page busy: ' + stalls.count + ' stalls over 200 ms, longest ' + Math.round(stalls.longest) + ' ms, total ' +
          Math.round(stalls.total) + ' ms; recent ' + stalls.recent.join(' ') + ' | tokchat layout: ' + stats.passes + ' passes, ' +
          Math.round(stats.ms) + ' ms total, longest ' + stats.max.toFixed(1) + ' ms; page age ' + Math.round(performance.now() / 1000) + 's');
        out.push('remembered people ' + Object.keys(people).length + ' (' + Object.values(people).filter((p) => p.avatar).length + ' with pictures)');
        out.push('anchors list ' + (L ? (L.getAttribute('data-e2e') || 'chat-list-item parent') : 'none') + ' chat ' + (C ? 'yes' : 'none') +
          ' active ' + hasActiveChat(C) + ' composer ' + hasComposer(C) + ' tapped ' + (Date.now() < tappedUntil) + ' listForced ' + listForced +
          ' marks ' + [...document.querySelectorAll('[data-tc]')].map((e) => e.getAttribute('data-tc')).join(','));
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
          if (cs.position === 'fixed' || cs.position === 'sticky' || cs.position === 'absolute') s += ' ' + cs.position;
          if (cs.display === 'none') s += ' NONE';
          return s;
        };
        const key = (el) => (L && el.contains(L)) || (C && el.contains(C)) || el.hasAttribute('data-tc');
        const walk = (el, depth) => {
          if (out.length > 700 || depth > 22) return;
          const r = el.getBoundingClientRect();
          if (depth > 2 && (r.width < 60 || r.height < 24) && !el.hasAttribute('data-e2e') && !key(el)) return;
          if (['SCRIPT', 'STYLE', 'LINK', 'META', 'svg', 'SVG', 'PATH', 'NOSCRIPT'].includes(el.tagName)) return;
          out.push('  '.repeat(depth) + name(el));
          if (L && el === L) { [...el.children].slice(0, 2).forEach((c) => walk(c, depth + 1)); out.push('  '.repeat(depth + 1) + '… ' + el.children.length + ' children'); return; }
          for (const c of el.children) walk(c, depth + 1);
        };
        const chain = (label, el) => {
          if (!el) return;
          out.push(label + ' ancestors:');
          for (let a = el; a && a !== document.documentElement; a = a.parentElement) {
            const cs = getComputedStyle(a);
            out.push('  ' + name(a) + ' d=' + cs.display + ' pos=' + cs.position + ' tf=' + cs.transform + ' w=' + cs.width +
              ' flex=' + cs.flex + ' ov=' + cs.overflow + ' z=' + cs.zIndex);
          }
        };
        chain('list', L); chain('chat', C);
        const res = performance.getEntriesByType('resource');
        const avatars = res.filter((r) => /tiktokcdn|ibyteimg|muscdn/.test(r.name) && /avt|avatar|tos-.*-avt/.test(r.name));
        out.push('requests ' + res.length + ', avatar images ' + avatars.length + ' (' + avatars.filter((r) => r.transferSize === 0 && r.decodedBodySize === 0).length + ' empty)');
        out.push('api calls (newest last; ms, bytes):');
        res.filter((r) => /\/api\/|im-api|\/v1\/message|\/aweme\//.test(r.name)).slice(-45).forEach((r) => {
          let u; try { u = new URL(r.name); } catch (e) { return; }
          out.push('  ' + Math.round(r.startTime / 1000) + 's ' + u.hostname.replace('.tiktok.com', '') + u.pathname + ' ' + Math.round(r.duration) + 'ms ' + r.transferSize + 'b');
        });
        if (document.body) walk(document.body, 0);
        return out.join('\n').slice(0, 60000);
      }

      ensureStyle();
      root.classList.toggle('tc-feed', isFeedNow());
      window.__tokchat = {
        showList() { listForced = true; tappedUntil = 0; clearTimeout(tapTimer); restoreConvId = ''; restoreConvKey = ''; layout(); },
        relayout() { listForced = false; tappedUntil = hasActiveChat(findChat()) ? 0 : Date.now() + 1500; layout(); },
        sync() { schedule(); },
        replyInfo, reply, openConversation, stats, go, closeMenu: () => closeMenu(),
        // The chat list is in its resting place (top of the list, nothing open over it): good to picture for launch.
        snapshotOK() {
          if (root.classList.contains('tc-chat-open') || document.getElementById('tcm')) return false;
          const rows = document.querySelectorAll('[data-e2e="dm-new-conversation-item"]');
          const sc = document.querySelector('[data-tc-scroll]');
          if (!rows.length || (sc && sc.scrollTop > 2) || (document.scrollingElement && document.scrollingElement.scrollTop > 2)) return false;
          return rows[0].getBoundingClientRect().top < 140;
        },
        resendConversations() { lastConvs = ''; sendConversations(); },
        diag,
      };
      schedule();
    })();
    """#
}
#endif

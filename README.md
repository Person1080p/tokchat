# TokChat

An iOS app for TikTok messages without the feed. You sign in with your TikTok account and get your chats.
Linked videos play one at a time, and the For You page can't be opened, so there's nothing to scroll.

## What it does
- **TikTok login**: TikTok's own login page (QR code, phone/email/username, Facebook/Google/Apple). Sign-in popups
  open in a sheet. Cookies persist, so you stay signed in.
- **Chats**: TikTok's messages page (tiktok.com/messages), so whatever TikTok's web messages support works here. In the phone layout the desktop page becomes
  single-pane: the chat list, or one open chat. **Chats** in the bottom bar goes back to the list.
- **Linked videos**: any video or photo link (in a chat, on a profile, a pasted `vm.tiktok.com/…` short link) opens
  in a sheet with TikTok's official embed player (`/player/v1/<id>?rel=0`). It plays one video with sound, with no
  next video and no related videos at the end. Share or copy the link from the sheet.
- **No feed scrolling**: For You (`/`, `/foryou`), Following, Friends, Explore and LIVE are blocked. Links to them
  do nothing ("For You is off"), their menu entries are hidden, and any feed page that loads anyway is hidden,
  frozen and replaced by messages. TikTok's own video pages (which scroll to the next video) are never shown either.
  Videos always go to the single-video player.
- **Find**: search people to message, or paste a TikTok link to watch it.
- **Comments**: the player's comment button opens the video's comments (and replies) in a native sheet, read from
  TikTok's comment API. Nothing in the player opens the TikTok app: its invisible "open in app" overlays are caught,
  and if the player fails it retries once instead of showing TikTok's carousel of other videos.
- **Fast start**: the chat list is saved as a picture whenever it's on screen, and shown the moment the app opens
  ("Updating") until TikTok's page has drawn the live list.
- **Remembered names and pictures**: TikTok's page draws chat rows before it knows who they're with (it only learns
  that when a chat is opened). TokChat remembers each conversation's name and a 96px copy of the picture (in the
  page's localStorage) and fills them into rows that are still blank.
- **Reply from a video**: a video opened from a chat says "Swipe up to reply to <name>". Swipe up on the video (or
  that strip), type, and send: the reply goes to that chat, quoting the message with the video.
- **Swipe to reply**: swipe a message right (it follows your finger, with a reply arrow) and let go to reply to it,
  with the cursor in the message box.
- **No zooming** in the chat list or chats (pinch, double tap, or the message box taking focus). In the video player,
  pinch to zoom into the video; it springs back when you let go. The player stays above the home indicator, with the
  reply strip below its controls.
- **Message notifications** (local, no push server): new messages are noticed in the chat list right away while the
  app is open, for ~30 s after leaving it, and then on iOS background refreshes (iOS picks the times, usually 15+
  minutes apart). Tapping one opens the conversation. Settings > New message notifications turns them off.
- `tokchat://open?url=<encoded TikTok link>` and `tokchat://messages` open the app (e.g. from Shortcuts).

## How it works
| file | role |
|---|---|
| `Sources/TokChatCore/Router.swift` | Foundation-only URL routing: feed / video / short link / messages / auth / external. Unit-tested on Linux. |
| `Sources/TokChat/WebController.swift` | The one WKWebView. Cancels feed + video navigations, watches `webView.url` for in-page (pushState) changes, resolves short links, opens sign-in popups, sends other sites to Safari. Uses a desktop Safari user agent because TikTok only serves messages to desktop browsers. |
| `Sources/TokChat/WebScripts.swift` | Injected JS/CSS: catches feed/video link taps before TikTok's router, hides feed nav entries, freezes feed pages, adds a device-width, non-zoomable viewport, swipe-to-reply on messages, single-pane messages, `__tokchat.diag()` |
| `Sources/TokChat/VideoPlayer.swift` | The single-video sheet (embed player framed in an iframe; the older `/embed/v2` view from the ⋯ menu), swipe-up reply, frame guard |
| `Sources/TokChat/CommentsView.swift` | Native comments sheet (TikTok comment API through the main web view) |
| `Sources/TokChat/ChatWatcher.swift` | Message notifications: compares chat-list snapshots from the page, background task + BGAppRefresh |
| `Sources/TokChat/RootView.swift`, `SettingsView.swift`, `AppModel.swift` | SwiftUI shell: bottom bar, toasts, alerts, settings |

**Settings**: site layout (Phone / Desktop zoomed out), single-pane chats on/off, sign out (clears TikTok's data),
**Copy page diagnostics** (the messages page's layout outline, with no message text, used to tune the single-pane CSS after a TikTok redesign).

**Not possible in a web wrapper**: TikTok's own push notifications (so notifications can be late, see above) and voice/video calls.

## Build and install (same workflow as YTP)
Built on Linux with xtool + Swift 6.4.3 (swiftly) + the Darwin SDK. The IPA is unsigned: **KravaSign signs it on the phone.**

```
./scripts/check.sh            # #if os(iOS) guard, swift build, swift test (TokChatCore)
./scripts/check.sh --ios      # + the IPA → xtool/TokChat.ipa
./scripts/package-ipa.sh      # xtool dev build --ipa -c release, then stamp 1.0.<commit count> into Info.plist
./scripts/release-ipa.sh      # build + GitHub release ios-v1.0.N with TokChat-1.0.N.ipa and TokChat.ipa
```
Never use `xtool dev build --sign` or `xtool setup`. After a toolchain change, `rm -rf .build xtool` first.

Newest build, always: `https://github.com/Person1080p/tokchat/releases/latest/download/TokChat.ipa`.
Add that URL in KravaSign, or download the IPA and import it, then sign with the same certificate each time so
updates install in place (the bundle id is `com.tokchat.app`, and every build number is higher than the last).

### Mac mini (simulator)
```
./scripts/mac-sim-build.sh                       # sync to mac:~/tokchat-ci, xcodebuild for the simulator, link TokChat.app
./scripts/mac-sim-run.sh --os 27.0 --url https://www.tiktok.com/@scout2015/video/6718335390845095173
```
Screenshots land in `.sim-shots/<os>/` (gitignored). Links are passed as the `-tcOpenURL` launch argument.
Launch with `-tcNoPrompt YES` to skip the notification permission prompt (a headless Simulator can't answer it).
Simulator builds also run `Documents/tc-eval.js` from the app's data container in the page (an async function body; a first line `//player` targets the video player)
and write the result to `Documents/tc-eval.out`, for inspecting a signed-in page from the host.

`scripts/make-icon.py` draws `Resources/AppIcon.png` (pure Python).

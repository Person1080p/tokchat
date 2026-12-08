import Foundation
import Testing
@testable import TokChatCore

private func u(_ s: String) -> URL { URL(string: s)! }

@Suite struct RouterTests {
    @Test(arguments: [
        "https://www.tiktok.com/", "https://www.tiktok.com", "https://www.tiktok.com/foryou",
        "https://www.tiktok.com/foryou?lang=en", "https://www.tiktok.com/following/", "https://www.tiktok.com/friends",
        "https://www.tiktok.com/explore", "https://www.tiktok.com/live", "https://www.tiktok.com/live/abc",
        "https://m.tiktok.com/", "https://tiktok.com/ForYou",
    ])
    func feedsAreBlocked(_ s: String) {
        #expect(Router.route(u(s)) == .blockedFeed)
    }

    @Test func messagesAndOtherPages() {
        #expect(Router.route(u("https://www.tiktok.com/messages")) == .messages)
        #expect(Router.route(u("https://www.tiktok.com/messages?lang=en&u=123")) == .messages)
        #expect(Router.route(u("https://www.tiktok.com/login/phone-or-email")) == .tiktok)
        #expect(Router.route(u("https://www.tiktok.com/@someone")) == .tiktok)
        #expect(Router.route(u("https://www.tiktok.com/@someone/live")) == .tiktok)
        #expect(Router.route(u("https://www.tiktok.com/search/user?q=x")) == .tiktok)
        #expect(Router.route(u("https://www.tiktok.com/setting")) == .tiktok)
        #expect(Router.route(u("https://www.tiktok.com/livestream")) == .tiktok)
    }

    @Test func videoLinks() {
        let v = Router.videoLink(in: u("https://www.tiktok.com/@scout2015/video/6718335390845095173?is_from_webapp=1"))
        #expect(v?.id == "6718335390845095173")
        #expect(v?.kind == .video)
        #expect(Router.videoLink(in: u("https://www.tiktok.com/@a.b_c/photo/7300000000000000000"))?.kind == .photo)
        #expect(Router.videoLink(in: u("https://m.tiktok.com/v/6718335390845095173.html"))?.id == "6718335390845095173")
        #expect(Router.videoLink(in: u("https://www.tiktok.com/embed/v2/6718335390845095173"))?.id == "6718335390845095173")
        #expect(Router.videoLink(in: u("https://www.tiktok.com/player/v1/6718335390845095173"))?.id == "6718335390845095173")
        #expect(Router.videoLink(in: u("https://www.tiktok.com/@a/video/notanumber")) == nil)
        #expect(Router.videoLink(in: u("https://example.com/@a/video/123")) == nil)
        if case .video(let link) = Router.route(u("https://www.tiktok.com/@a/video/123")) {
            #expect(link.id == "123")
        } else {
            Issue.record("expected a video route")
        }
    }

    @Test func playerURLsHaveNoRelatedVideos() {
        let v = VideoLink(id: "123")
        #expect(v.playerURL.absoluteString.hasPrefix("https://www.tiktok.com/player/v1/123?"))
        #expect(v.playerURL.query?.contains("rel=0") == true)
        #expect(VideoLink(id: "9", kind: .photo).preferredURL == u("https://www.tiktok.com/embed/v2/9"))
    }

    @Test func shareURLDropsTracking() {
        let v = Router.videoLink(in: u("https://www.tiktok.com/@a/video/123?_r=1&_t=abc"))!
        #expect(v.shareURL == u("https://www.tiktok.com/@a/video/123"))
        #expect(VideoLink(id: "5").shareURL == u("https://www.tiktok.com/@/video/5"))
    }

    @Test func shortLinks() {
        #expect(Router.route(u("https://vm.tiktok.com/ZMabc123/")) == .shortLink(u("https://vm.tiktok.com/ZMabc123/")))
        #expect(Router.route(u("https://vt.tiktok.com/ZSabc/")) == .shortLink(u("https://vt.tiktok.com/ZSabc/")))
        #expect(Router.route(u("https://www.tiktok.com/t/ZTabc/")) == .shortLink(u("https://www.tiktok.com/t/ZTabc/")))
        #expect(Router.route(u("https://vm.tiktok.com/")) != .blockedFeed)
    }

    @Test func authAndExternal() {
        #expect(Router.route(u("https://accounts.google.com/o/oauth2/auth?x=1")) == .auth)
        #expect(Router.route(u("https://appleid.apple.com/auth/authorize")) == .auth)
        #expect(Router.route(u("https://www.facebook.com/dialog/oauth")) == .auth)
        #expect(Router.route(u("https://example.com/page")) == .external(u("https://example.com/page")))
        #expect(Router.route(u("mailto:a@b.c")) == .external(u("mailto:a@b.c")))
        #expect(Router.route(u("about:blank")) == .passThrough)
        #expect(Router.route(u("https://nottiktok.com/")) == .external(u("https://nottiktok.com/")))
    }

    @Test func linksInText() {
        #expect(Router.firstTikTokURL(in: "look https://vm.tiktok.com/ZM123/ lol") == u("https://vm.tiktok.com/ZM123/"))
        #expect(Router.firstTikTokURL(in: "https://example.com then https://www.tiktok.com/@a/video/1")
            == u("https://www.tiktok.com/@a/video/1"))
        #expect(Router.firstTikTokURL(in: "nothing here") == nil)
    }

    @Test func appURLs() {
        #expect(Router.target(ofAppURL: u("tokchat://messages")) == Router.messagesURL)
        #expect(Router.target(ofAppURL: u("tokchat://open?url=https%3A%2F%2Fvm.tiktok.com%2FZM1%2F"))
            == u("https://vm.tiktok.com/ZM1/"))
        #expect(Router.target(ofAppURL: u("https://www.tiktok.com/")) == nil)
    }
}

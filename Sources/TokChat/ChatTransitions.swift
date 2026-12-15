#if os(iOS)
import SwiftUI
import UIKit
import WebKit

/// Holds the main web view and moves between the chat list and a chat the way Messages does: the chat slides in over
/// the list (which shifts left and dims), and slides back out, also following a swipe from the left edge.
///
/// The page has one view for both, so each transition pictures the side that's leaving (a snapshot view), switches
/// the page underneath it, and animates the picture and the live page.
final class MainWebContainer: UIView, UIGestureRecognizerDelegate {
    let webView: WKWebView
    weak var controller: WebController?

    private enum Phase { case idle, opening, closing, swiping, reopening, animating }
    private var phase = Phase.idle
    private var cover: UIView?
    private let dim = UIView()
    private var fallback: DispatchWorkItem?
    private static let parallax: CGFloat = 0.3
    private static let dimAlpha: CGFloat = 0.28

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        backgroundColor = .black
        clipsToBounds = true
        webView.frame = bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(webView)
        dim.backgroundColor = .black
        dim.isUserInteractionEnabled = false
        let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgePan(_:)))
        pan.edges = .left
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    // MARK: Saved chat list

    /// The saved picture of the chat list, over the page while it loads. Drawn in the web view's own bounds at its
    /// natural size, so it lines up exactly with the live list that replaces it. A tap takes it away.
    private lazy var coverView: UIImageView = {
        let v = UIImageView()
        v.contentMode = .top
        v.clipsToBounds = true
        v.backgroundColor = .black
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.isUserInteractionEnabled = true
        v.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(coverTapped)))
        return v
    }()

    func setCover(_ image: UIImage?) {
        if let image {
            coverView.layer.removeAllAnimations()
            coverView.image = image
            coverView.alpha = 1
            coverView.frame = bounds
            if coverView.superview == nil { addSubview(coverView) }
            bringSubviewToFront(coverView)
        } else if coverView.superview != nil, coverView.alpha == 1 {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState]) {
                self.coverView.alpha = 0
            } completion: { done in
                if done, self.coverView.alpha == 0 { self.coverView.removeFromSuperview() }
            }
        }
    }

    @objc private func coverTapped() { controller?.model?.launchSnapshot = nil }

    private var width: CGFloat { max(bounds.width, 1) }

    private func snapshot() -> UIView? {
        guard window != nil, bounds.width > 0, let s = webView.snapshotView(afterScreenUpdates: false) else { return nil }
        s.frame = bounds
        return s
    }

    private func shadow(_ v: UIView, _ on: Bool) {
        v.layer.shadowColor = UIColor.black.cgColor
        v.layer.shadowOpacity = on ? 0.45 : 0
        v.layer.shadowRadius = 14
        v.layer.shadowOffset = .zero
        v.layer.shadowPath = on ? UIBezierPath(rect: v.bounds).cgPath : nil
    }

    private func after(_ seconds: Double, _ f: @escaping () -> Void) {
        fallback?.cancel()
        let w = DispatchWorkItem(block: f)
        fallback = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    private func cleanup() {
        fallback?.cancel(); fallback = nil
        cover?.removeFromSuperview(); cover = nil
        dim.removeFromSuperview()
        webView.transform = .identity
        shadow(webView, false)
        phase = .idle
    }

    // MARK: Opening a chat

    /// A chat row was tapped: hold the list's picture over the page, then let the page open the chat.
    func chatWillOpen(go: @escaping () -> Void) {
        guard phase == .idle, let s = snapshot() else { go(); return }
        addSubview(s)
        cover = s
        phase = .opening
        go()
        after(1.0) { [weak self] in self?.cleanup() }
    }

    /// The page says which pane is showing.
    func pageState(chatOpen: Bool) {
        switch (phase, chatOpen) {
        case (.opening, true): DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { self.slideChatIn() }
        case (.closing, false): DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { self.slideChatOut() }
        case (.reopening, true): DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.cleanup() }
        default: break
        }
    }

    private func slideChatIn() {
        guard phase == .opening, let list = cover else { return }
        fallback?.cancel()
        phase = .animating
        insertSubview(list, belowSubview: webView)
        dim.frame = bounds; dim.alpha = 0
        insertSubview(dim, aboveSubview: list)
        shadow(webView, true)
        webView.transform = CGAffineTransform(translationX: width, y: 0)
        UIView.animate(withDuration: 0.48, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            self.webView.transform = .identity
            list.transform = CGAffineTransform(translationX: -self.width * Self.parallax, y: 0)
            self.dim.alpha = Self.dimAlpha
        } completion: { _ in self.cleanup() }
    }

    // MARK: Back to the list

    /// Back button: picture the chat, show the list under it, slide the picture away.
    func closeChat(showList: @escaping () -> Void) {
        guard phase == .idle, let s = snapshot() else { showList(); return }
        addSubview(s)
        cover = s
        phase = .closing
        showList()
        after(1.0) { [weak self] in self?.cleanup() }
    }

    private func slideChatOut() {
        guard phase == .closing, let chat = cover else { return }
        fallback?.cancel()
        phase = .animating
        layoutForSwipe(chat)
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            self.setProgress(1, chat)
        } completion: { _ in self.cleanup() }
    }

    private func layoutForSwipe(_ chat: UIView) {
        bringSubviewToFront(chat)
        dim.frame = bounds
        insertSubview(dim, belowSubview: chat)
        shadow(chat, true)
        setProgress(0, chat)
    }

    /// 0: the chat covers the screen; 1: it's gone and the list is in place.
    private func setProgress(_ p: CGFloat, _ chat: UIView) {
        chat.transform = CGAffineTransform(translationX: width * p, y: 0)
        webView.transform = CGAffineTransform(translationX: -width * Self.parallax * (1 - p), y: 0)
        dim.alpha = Self.dimAlpha * (1 - p)
    }

    @objc private func edgePan(_ g: UIScreenEdgePanGestureRecognizer) {
        let p = min(max(g.translation(in: self).x / width, 0), 1)
        switch g.state {
        case .began:
            guard phase == .idle, let s = snapshot() else { return }
            addSubview(s)
            cover = s
            phase = .swiping
            layoutForSwipe(s)
            controller?.showChatListNow()
        case .changed:
            guard phase == .swiping, let chat = cover else { return }
            setProgress(p, chat)
        case .ended, .cancelled, .failed:
            guard phase == .swiping, let chat = cover else { return }
            let v = g.velocity(in: self).x
            let done = g.state == .ended && (v > 500 || (p > 0.4 && v > -150))
            let remaining = max((done ? 1 - p : p) * width, 1)
            phase = .animating
            UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 1,
                           initialSpringVelocity: min(abs(v) / remaining, 8), options: [.allowUserInteraction]) {
                self.setProgress(done ? 1 : 0, chat)
            } completion: { _ in
                if done { self.cleanup(); return }
                // Not far enough: the chat comes back. Its picture stays up until the page shows it again.
                self.phase = .reopening
                self.controller?.reopenChat()
                self.after(0.8) { [weak self] in self?.cleanup() }
            }
        default: break
        }
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g is UIScreenEdgePanGestureRecognizer else { return super.gestureRecognizerShouldBegin(g) }
        return phase == .idle && controller?.model?.chatOpen == true
    }
}

/// Puts the app's one main web view, in its transition container, on screen.
struct MainWebHost: UIViewRepresentable {
    let controller: WebController
    /// The saved chat list shown over the page while it loads.
    var cover: UIImage?
    func makeUIView(context: Context) -> MainWebContainer {
        let c = MainWebContainer(webView: controller.webView)
        c.controller = controller
        controller.container = c
        return c
    }
    func updateUIView(_ uiView: MainWebContainer, context: Context) { uiView.setCover(cover) }
}
#endif

import Foundation
#if canImport(WebKit)
    import WebKit
    #if canImport(OSLog)
        import OSLog
    #endif

    /// scheme + host + port of a URL or a WebKit security origin, compared the way a browser does
    /// (port 0, or an absent one, is the scheme's default).
    struct FormOrigin: Equatable {
        let scheme: String
        let host: String
        let port: Int

        init?(url: URL) {
            guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else {
                return nil
            }
            self.init(scheme: scheme, host: host, port: url.port ?? 0)
        }

        init(scheme: String, host: String, port: Int) {
            self.scheme = scheme.lowercased()
            self.host = host.lowercased()
            switch (port, self.scheme) {
            case (0, "https"): self.port = 443
            case (0, "http"): self.port = 80
            default: self.port = port
            }
        }

        init(_ origin: WKSecurityOrigin) {
            self.init(scheme: origin.protocol, host: origin.host, port: origin.port)
        }
    }

    /// The secure surface of a Lead Generation form: a WKWebView with no persistent storage that
    /// accepts one page, the launch URL's origin, in its main frame, and talks to it only through
    /// the `AdmoaiBridge` object.
    @MainActor
    final class SecureFormWebView: NSObject, LeadFormTransport {
        static let handlerName = "AdmoaiBridge"

        let webView: WKWebView
        var onMessage: ((String) -> Void)?
        var onLoadFailed: ((LeadFormLoadFailure) -> Void)?
        var onCommit: (() -> Void)?
        /// Counts, for tests and for support: how many page messages / navigations were refused.
        private(set) var refusedMessageCount = 0
        private(set) var cancelledNavigationCount = 0

        private let origin: FormOrigin?
        /// A scheme besides `https` the navigation rule accepts. Tests only: WebKit cannot serve
        /// `https` from a test, so a page is served from a scheme handler instead.
        private let extraAllowedScheme: String?
        private let logger: Logger
        private var isTornDown = false
        /// The one navigation the surface lets through: the load the SDK itself just asked for.
        private var expectedLoad: URL?
        /// Whether a page has committed in the main frame since the last load the SDK started.
        private var hasCommitted = false
        /// After teardown the live web view may stay mounted in the app's hierarchy: it shows an empty
        /// document and cancels every navigation, but for the one blank load the SDK itself starts.
        private var blankLoadPending = false
        /// Whether any form page has committed in this view. A second load of the launch address
        /// would then be a same-document navigation on recent WebKit (the page dropped its fragment
        /// with `history.replaceState`), which loads nothing; so it goes through a blank document.
        private var everCommitted = false
        /// The load waiting for the blank document in between to commit.
        private var loadAfterBlank: URL?
        /// The one blank navigation the surface lets through before that load.
        private var blankStepPending = false

        convenience init(launchURL: URL, logger: Logger) {
            self.init(launchURL: launchURL, logger: logger, allowedSchemeForTesting: nil, schemeHandlerForTesting: nil)
        }

        init(
            launchURL: URL,
            logger: Logger,
            allowedSchemeForTesting: String?,
            schemeHandlerForTesting: WKURLSchemeHandler?
        ) {
            origin = FormOrigin(url: launchURL)
            extraAllowedScheme = allowedSchemeForTesting?.lowercased()
            self.logger = logger

            let configuration = WKWebViewConfiguration()
            if let allowedSchemeForTesting, let schemeHandlerForTesting {
                configuration.setURLSchemeHandler(schemeHandlerForTesting, forURLScheme: allowedSchemeForTesting)
            }
            configuration.websiteDataStore = .nonPersistent()
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            let controller = WKUserContentController()
            controller.addUserScript(WKUserScript(
                source: Self.bridgeScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
            controller.addUserScript(WKUserScript(
                source: Self.denialsScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
            configuration.userContentController = controller
            webView = WKWebView(frame: .zero, configuration: configuration)
            // A long press on the privacy link must not offer a preview whose "Open" leaves the form.
            webView.allowsLinkPreview = false
            if #available(iOS 16.4, macOS 13.3, *) {
                webView.isInspectable = false
            }
            super.init()
            // The content controller retains its handler; a weak proxy keeps that from retaining us.
            controller.add(WeakScriptMessageHandler(self), contentWorld: .page, name: Self.handlerName)
            webView.navigationDelegate = self
            webView.uiDelegate = self
        }

        // MARK: LeadFormTransport

        func load(_ url: URL) {
            guard !isTornDown else { return }
            hasCommitted = false
            guard everCommitted else {
                startLoad(url)
                return
            }
            // A page already ran here: leave it for a blank document first, so the launch address
            // builds a new page instead of navigating within the old one.
            loadAfterBlank = url
            blankStepPending = true
            expectedLoad = nil
            webView.loadHTMLString("", baseURL: nil)
        }

        private func startLoad(_ url: URL) {
            expectLoad(of: url)
            hasCommitted = false
            webView.load(URLRequest(url: url))
        }

        /// Arms the navigation lock for one main-frame GET of exactly `url`.
        func expectLoad(of url: URL) {
            expectedLoad = url
        }

        /// Delivers one JSON string to the page as the `data` of a `message` event. The text travels
        /// as a call argument, never inside script source.
        func send(_ message: String) {
            guard !isTornDown else { return }
            webView.callAsyncJavaScript(
                "window.AdmoaiBridge.__deliver(data)",
                arguments: ["data": message],
                in: nil,
                in: .page,
                completionHandler: nil
            )
        }

        func teardown() {
            guard !isTornDown else { return }
            isTornDown = true
            loadAfterBlank = nil
            blankStepPending = false
            onMessage = nil
            onLoadFailed = nil
            onCommit = nil
            let controller = webView.configuration.userContentController
            controller.removeScriptMessageHandler(forName: Self.handlerName, contentWorld: .page)
            controller.removeAllUserScripts()
            webView.stopLoading()
            // The navigation delegate stays: it is what cancels everything from now on. Replace the
            // document so nothing of the form (or what the viewer typed) stays on screen.
            expectedLoad = nil
            blankLoadPending = true
            webView.loadHTMLString("", baseURL: nil)
        }

        // MARK: Filter

        /// A page message reaches the bridge only from the main frame, from the launch origin, as text.
        nonisolated static func accepts(isMainFrame: Bool, origin: FormOrigin, expected: FormOrigin?,
                                        body: Any) -> String?
        {
            guard isMainFrame, origin == expected, let text = body as? String else { return nil }
            return text
        }

        /// The navigation rule: only the load the SDK asked for, once: a main-frame GET over https of
        /// exactly that address. Everything else is cancelled, including a reload, a second load of
        /// the launch address, a form POST to it, another path on the same origin and a redirect.
        nonisolated static func allowsNavigation(
            to url: URL?,
            method: String?,
            inMainFrame: Bool,
            expected: URL?,
            extraScheme: String? = nil
        ) -> Bool {
            guard inMainFrame, let url, let expected,
                  let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == extraScheme,
                  (method ?? "GET").uppercased() == "GET" else { return false }
            return withoutFragment(url) == withoutFragment(expected)
        }

        /// WebKit may or may not keep the fragment on the request it reports; the launch address's
        /// fragment carries no server-visible data, so the comparison leaves it out.
        private nonisolated static func withoutFragment(_ url: URL) -> String {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                return url.absoluteString
            }
            components.fragment = nil
            // Scheme and host are case-insensitive; the path and query are not.
            components.scheme = components.scheme?.lowercased()
            components.host = components.host?.lowercased()
            return components.string ?? url.absoluteString
        }

        /// Decides one navigation and spends what it consumes: the armed load before teardown; after
        /// teardown nothing is allowed except the single blank document the SDK loads itself.
        func permitsNavigation(to url: URL?, method: String?, inMainFrame: Bool) -> Bool {
            if isTornDown {
                let allowed = blankLoadPending && inMainFrame && url?.absoluteString == "about:blank"
                blankLoadPending = false
                return allowed
            }
            if blankStepPending, inMainFrame, url?.absoluteString == "about:blank" {
                blankStepPending = false
                return true
            }
            let allowed = Self.allowsNavigation(
                to: url,
                method: method,
                inMainFrame: inMainFrame,
                expected: expectedLoad,
                extraScheme: extraAllowedScheme
            )
            if allowed {
                expectedLoad = nil
            }
            return allowed
        }

        fileprivate func receive(_ message: WKScriptMessage) {
            guard !isTornDown else { return }
            let frame = message.frameInfo
            guard let text = Self.accepts(
                isMainFrame: frame.isMainFrame,
                origin: FormOrigin(frame.securityOrigin),
                expected: origin,
                body: message.body
            ) else {
                refusedMessageCount += 1
                logger.warning("Lead form surface refused a page message from an unexpected frame or origin")
                return
            }
            onMessage?(text)
        }

        // MARK: Page-side object

        /// Defines `window.AdmoaiBridge`: `postMessage(text)` to the app, and a `message` event
        /// target (`onmessage`, `addEventListener`) the app delivers to through `__deliver`.
        /// Makes `navigator.geolocation` answer `PERMISSION_DENIED` without ever prompting, makes
        /// `getUserMedia` (standard and legacy) refuse with `NotAllowedError` without ever prompting
        /// (the delegate denial covers iOS 15 and later; this covers 14.3 to 14.8), and turns the
        /// long-press callout off on links and images. Defined the way `AdmoaiBridge` is: the page
        /// cannot put its own back. The callout is set through the CSSOM, not a style element: the
        /// form's `style-src 'self'` refuses inline style elements but not property sets.
        private static let denialsScript = """
        (function () {
          var lock = function (target, name, value) {
            try { Object.defineProperty(target, name, { value: value, writable: false, configurable: false }); } catch (e) {}
          };
          try {
            var denied = { code: 1, message: 'User denied Geolocation', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 };
            var refuse = function (success, failure) {
              if (typeof failure === 'function') { setTimeout(function () { try { failure(denied); } catch (e) {} }, 0); }
            };
            var geolocation = Object.freeze({
              getCurrentPosition: function (success, failure) { refuse(success, failure); },
              watchPosition: function (success, failure) { refuse(success, failure); return 0; },
              clearWatch: function () {}
            });
            if (window.Geolocation && Geolocation.prototype) {
              ['getCurrentPosition', 'watchPosition', 'clearWatch'].forEach(function (name) {
                lock(Geolocation.prototype, name, geolocation[name]);
              });
            }
            lock(navigator, 'geolocation', geolocation);
          } catch (e) {}
          try {
            var refuseMedia = function () {
              return Promise.reject(new DOMException('Permission denied', 'NotAllowedError'));
            };
            if (navigator.mediaDevices) {
              if (window.MediaDevices && MediaDevices.prototype) { lock(MediaDevices.prototype, 'getUserMedia', refuseMedia); }
              lock(navigator.mediaDevices, 'getUserMedia', refuseMedia);
            }
            var refuseLegacy = function (constraints, success, failure) {
              if (typeof failure === 'function') {
                setTimeout(function () { try { failure(new DOMException('Permission denied', 'NotAllowedError')); } catch (e) {} }, 0);
              }
            };
            ['getUserMedia', 'webkitGetUserMedia'].forEach(function (name) {
              if (typeof navigator[name] === 'function') {
                if (window.Navigator && Navigator.prototype) { lock(Navigator.prototype, name, refuseLegacy); }
                lock(navigator, name, refuseLegacy);
              }
            });
          } catch (e) {}
          var noCallout = function () {
            if (document.documentElement) {
              document.documentElement.style.setProperty('-webkit-touch-callout', 'none');
              return true;
            }
            return false;
          };
          if (!noCallout()) { document.addEventListener('DOMContentLoaded', noCallout); }
        })();
        """

        private static let bridgeScript = """
        (function () {
          if (window.AdmoaiBridge) { return; }
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.AdmoaiBridge;
          var listeners = [];
          var bridge = {
            onmessage: null,
            postMessage: function (text) {
              if (typeof text === 'string' && handler) { handler.postMessage(text); }
            },
            addEventListener: function (type, listener) {
              if (type === 'message' && typeof listener === 'function' && listeners.indexOf(listener) < 0) {
                listeners.push(listener);
              }
            },
            removeEventListener: function (type, listener) {
              var index = listeners.indexOf(listener);
              if (type === 'message' && index >= 0) { listeners.splice(index, 1); }
            },
            __deliver: function (data) {
              var event = new MessageEvent('message', { data: data });
              if (typeof bridge.onmessage === 'function') {
                try { bridge.onmessage(event); } catch (e) {}
              }
              listeners.slice().forEach(function (listener) {
                try { listener.call(bridge, event); } catch (e) {}
              });
            }
          };
          Object.defineProperty(window, 'AdmoaiBridge', { value: bridge, writable: false, configurable: false });
        })();
        """
    }

    // MARK: - Delegates

    extension SecureFormWebView: WKNavigationDelegate, WKUIDelegate {
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            let isMainFrame = navigationAction.targetFrame?.isMainFrame == true
            let allowed = permitsNavigation(
                to: navigationAction.request.url,
                method: navigationAction.request.httpMethod,
                inMainFrame: isMainFrame
            )
            if !allowed {
                cancelledNavigationCount += 1
                logger.warning("Lead form surface cancelled a navigation it did not start")
            }
            decisionHandler(allowed ? .allow : .cancel)
            // Refused before any page committed (the launch address redirected): no form will ever
            // answer. Refused after a commit (the page redirected, reloaded or went elsewhere): the
            // navigation is cancelled and the form ends, since nothing says what the page is now in.
            // After teardown the surface cancels everything on purpose and reports nothing.
            if !allowed, isMainFrame, !isTornDown {
                onLoadFailed?(hasCommitted ? .navigatedAway : .blocked)
            }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            // The blank document a torn-down surface loads is not the form's page.
            guard !isTornDown else { return }
            if let next = loadAfterBlank, webView.url?.absoluteString == "about:blank" {
                // The blank document between two form pages: not a form page, so no commit is
                // reported; the reload proper starts now.
                loadAfterBlank = nil
                startLoad(next)
                return
            }
            everCommitted = true
            hasCommitted = true
            onCommit?()
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            reportLoadFailure(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportLoadFailure(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            logger.warning("Lead form surface lost its web content process")
            onLoadFailed?(.rendererLost)
        }

        /// A navigation the surface itself cancelled is not a failure of the form.
        private func reportLoadFailure(_ error: Error) {
            let nsError = error as NSError
            let cancelled = nsError.code == NSURLErrorCancelled
                || (nsError.domain == "WebKitErrorDomain" && nsError.code == 102)
            guard !cancelled else { return }
            logger.warning("Lead form surface could not load the form page")
            onLoadFailed?(.transient)
        }

        /// The form page's own HTTP status. WebKit renders an error page as a page, so a 4xx or
        /// 5xx would otherwise wait forever for a bridge_ready that never comes.
        nonisolated static func loadFailure(forStatus status: Int) -> LeadFormLoadFailure? {
            switch status {
            case ..<400: nil
            case 408, 429: .transient // a timeout, or the form routes' in-flight cap: try again
            case 400 ..< 500: .unavailable
            default: .transient
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            guard navigationResponse.isForMainFrame,
                  let status = (navigationResponse.response as? HTTPURLResponse)?.statusCode,
                  let failure = Self.loadFailure(forStatus: status)
            else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            logger.warning("Lead form surface got HTTP \(status, privacy: .public) for the form page")
            onLoadFailed?(failure)
        }

        // MARK: Denials: the form asks for nothing the viewer did not agree to inside the form.

        /// Camera and microphone: never, whatever the page asks.
        @available(iOS 15.0, macOS 12.0, *)
        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
        ) {
            decisionHandler(.deny)
        }

        /// A JavaScript alert, confirm or prompt would stack a system dialog over the form and
        /// block its script: each is answered at once, with the refusing answer.
        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor @Sendable () -> Void
        ) {
            completionHandler()
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
        ) {
            completionHandler(false)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor @Sendable (String?) -> Void
        ) {
            completionHandler(nil)
        }

        #if canImport(UIKit)
            /// No context menu: its "Open" would take the privacy link out of the form.
            func webView(
                _ webView: WKWebView,
                contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
                completionHandler: @escaping @MainActor @Sendable (UIContextMenuConfiguration?) -> Void
            ) {
                completionHandler(nil)
            }
        #endif

        /// No popups: the form never opens another window.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }

    /// Forwards to its target without retaining it.
    @MainActor
    private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
        private weak var target: SecureFormWebView?

        init(_ target: SecureFormWebView) {
            self.target = target
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            target?.receive(message)
        }
    }
#endif

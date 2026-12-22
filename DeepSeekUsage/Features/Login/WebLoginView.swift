import SwiftUI
import WebKit

/// In-app browser that opens the official DeepSeek sign-in page.
/// After the user signs in normally (SMS code / QR code / password), the
/// web console's `userToken` is captured without touching the user's password.
struct WebLoginView: UIViewRepresentable {
    let onToken: (String) -> Void
    var onLoadingChange: (Bool) -> Void = { _ in }
    var onError: (String?) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(onToken: onToken, onLoadingChange: onLoadingChange, onError: onError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()

        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "dsToken")
        controller.addUserScript(WKUserScript(
            source: WebLoginView.probeScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = DeepSeekAPI.desktopUserAgent
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground

        context.coordinator.webView = webView
        context.coordinator.startPolling()

        if let url = URL(string: "https://platform.deepseek.com/sign_in") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "dsToken")
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
    }

    /// Injected at document start. Captures the token from:
    /// 1) Authorization headers used by fetch / XHR
    /// 2) localStorage / sessionStorage writes
    /// 3) the fallback poller below (reads storage and cookies periodically)
    static let probeScript = #"""
    (function(){
      if (window.__dsTokenProbeInstalled) { return; }
      window.__dsTokenProbeInstalled = true;

      function post(t) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.dsToken) {
            window.webkit.messageHandlers.dsToken.postMessage(t);
          }
        } catch(e) {}
      }
      function clean(v) {
        if (typeof v !== 'string') { return null; }
        v = v.trim();
        if (v.toLowerCase().indexOf('bearer ') === 0) { v = v.slice(7).trim(); }
        if (v.length < 24 || v.indexOf(' ') >= 0 || v.indexOf('<') >= 0 || v.indexOf('"') >= 0) { return null; }
        return v;
      }
      function fromRaw(raw) {
        if (!raw) { return null; }
        try {
          var v = JSON.parse(raw);
          if (typeof v === 'string') { return clean(v); }
          if (v && typeof v.value === 'string') { return clean(v.value); }
          if (v && typeof v.token === 'string') { return clean(v.token); }
        } catch(e) {}
        return clean(raw);
      }
      function scanStorage() {
        try {
          var t = fromRaw(localStorage.getItem('userToken'));
          if (t) { return t; }
        } catch(e) {}
        try {
          var t2 = fromRaw(sessionStorage.getItem('userToken'));
          if (t2) { return t2; }
        } catch(e) {}
        try {
          var m = String(document.cookie || '').match(/(?:^|;\s*)userToken=([^;]+)/);
          if (m) { var t3 = clean(decodeURIComponent(m[1])); if (t3) { return t3; } }
        } catch(e) {}
        return null;
      }
      function report(t) { if (t) { post(t); } }
      function checkHeaders(headers) {
        try {
          if (!headers) { return; }
          if (typeof Headers !== 'undefined' && headers instanceof Headers) {
            var a = headers.get('authorization');
            var t = clean(a);
            if (t) { report(t); }
          } else if (Array.isArray(headers)) {
            for (var i = 0; i < headers.length; i++) {
              if (String(headers[i][0]).toLowerCase() === 'authorization') {
                var t2 = clean(headers[i][1]);
                if (t2) { report(t2); }
              }
            }
          } else if (typeof headers === 'object') {
            for (var k in headers) {
              if (Object.prototype.hasOwnProperty.call(headers, k) && String(k).toLowerCase() === 'authorization') {
                var t3 = clean(headers[k]);
                if (t3) { report(t3); }
              }
            }
          }
        } catch(e) {}
      }

      report(scanStorage());

      try {
        var originalSetItem = Storage.prototype.setItem;
        Storage.prototype.setItem = function(k, v) {
          try {
            if (String(k).indexOf('userToken') >= 0) {
              var t = fromRaw(v);
              if (t) { report(t); }
            }
          } catch(e) {}
          return originalSetItem.apply(this, arguments);
        };
      } catch(e) {}

      try {
        var originalFetch = window.fetch;
        if (originalFetch && !originalFetch.__dsProbe) {
          var wrappedFetch = function(input, init) {
            try {
              if (init && init.headers) { checkHeaders(init.headers); }
              if (input && input.headers) { checkHeaders(input.headers); }
            } catch(e) {}
            return originalFetch.apply(this, arguments);
          };
          wrappedFetch.__dsProbe = true;
          window.fetch = wrappedFetch;
        }
      } catch(e) {}

      try {
        var originalOpen = XMLHttpRequest.prototype.open;
        var originalSetHeader = XMLHttpRequest.prototype.setRequestHeader;
        XMLHttpRequest.prototype.open = function() {
          return originalOpen.apply(this, arguments);
        };
        XMLHttpRequest.prototype.setRequestHeader = function(k, v) {
          try {
            if (String(k).toLowerCase() === 'authorization') {
              var t = clean(v);
              if (t) { report(t); }
            }
          } catch(e) {}
          return originalSetHeader.apply(this, arguments);
        };
      } catch(e) {}

      setInterval(function() { report(scanStorage()); }, 800);
    })();
    """#

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        weak var webView: WKWebView?
        private let onToken: (String) -> Void
        private let onLoadingChange: (Bool) -> Void
        private let onError: (String?) -> Void
        private var timer: Timer?
        private var lastToken: String?
        private var stopped = false
        private var pageLoaded = false
        private var reportedHTTPError = false

        init(onToken: @escaping (String) -> Void,
             onLoadingChange: @escaping (Bool) -> Void,
             onError: @escaping (String?) -> Void) {
            self.onToken = onToken
            self.onLoadingChange = onLoadingChange
            self.onError = onError
        }

        // MARK: Token capture

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "dsToken" else { return }
            if let token = message.body as? String {
                emit(token)
            }
        }

        func startPolling() {
            timer?.invalidate()
            let timer = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in
                self?.poll()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        func stop() {
            stopped = true
            timer?.invalidate()
            timer = nil
        }

        private func emit(_ raw: String) {
            guard !stopped else { return }
            let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard token.count >= 24 else { return }
            guard token != lastToken else { return }
            lastToken = token
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.stopped else { return }
                self.onToken(token)
            }
        }

        private func poll() {
            guard !stopped, pageLoaded, let webView else { return }
            let script = #"""
            (function(){
              function clean(v) {
                if (typeof v !== 'string') { return ''; }
                v = v.trim();
                if (v.toLowerCase().indexOf('bearer ') === 0) { v = v.slice(7).trim(); }
                if (v.length < 24 || v.indexOf(' ') >= 0 || v.indexOf('<') >= 0 || v.indexOf('"') >= 0) { return ''; }
                return v;
              }
              function fromRaw(raw) {
                if (!raw) { return ''; }
                try {
                  var v = JSON.parse(raw);
                  if (typeof v === 'string') { return clean(v); }
                  if (v && typeof v.value === 'string') { return clean(v.value); }
                  if (v && typeof v.token === 'string') { return clean(v.token); }
                } catch(e) {}
                return clean(raw);
              }
              try {
                var a = fromRaw(localStorage.getItem('userToken'));
                if (a) { return a; }
              } catch(e) {}
              try {
                var b = fromRaw(sessionStorage.getItem('userToken'));
                if (b) { return b; }
              } catch(e) {}
              try {
                var m = String(document.cookie || '').match(/(?:^|;\s*)userToken=([^;]+)/);
                if (m) { var c = clean(decodeURIComponent(m[1])); if (c) { return c; } }
              } catch(e) {}
              return '';
            })();
            """#
            webView.evaluateJavaScript(script) { [weak self] result, _ in
                guard let self, let token = result as? String, !token.isEmpty else { return }
                DispatchQueue.main.async {
                    self.emit(token)
                }
            }
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            pageLoaded = false
            reportedHTTPError = false
            DispatchQueue.main.async { [weak self] in
                self?.onError(nil)
                self?.onLoadingChange(true)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            pageLoaded = true
            DispatchQueue.main.async { [weak self] in
                self?.onError(nil)
                self?.onLoadingChange(false)
            }
            poll()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            pageLoaded = false
            DispatchQueue.main.async { [weak self] in self?.onLoadingChange(false) }
            report(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            pageLoaded = false
            DispatchQueue.main.async { [weak self] in self?.onLoadingChange(false) }
            report(error)
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            guard navigationResponse.isForMainFrame else {
                decisionHandler(.allow)
                return
            }
            if let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 400 {
                let message: String
                if http.statusCode == 429 {
                    message = "官方登录页访问受限（HTTP 429），请切换网络后重试"
                } else {
                    message = "官方登录页加载失败（HTTP \(http.statusCode)），请稍后重试"
                }
                pageLoaded = false
                reportedHTTPError = true
                DispatchQueue.main.async { [weak self] in
                    self?.onLoadingChange(false)
                    self?.onError(message)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        private func report(_ error: Error) {
            if reportedHTTPError { return }
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.onError("无法打开官方登录页，请检查网络后重试")
            }
        }

        // MARK: WKUIDelegate

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}

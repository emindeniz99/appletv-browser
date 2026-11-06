//
//  WebKitProbe.swift
//  Browser
//
//  Debug-only proof that the bridge in WebKitBridge.swift works: launched with
//  `-WBEngineProbe <url>`, the app creates a WKWebView through the protocols, loads the page
//  and prints its title. The UIWebView engine is untouched.
//

#if DEBUG
    import UIKit

    final class WebKitProbe: NSObject, WebKitNavigationDelegate {

        private static var current: WebKitProbe?

        private let webView: WebKitWebView
        private let started = CACurrentMediaTime()

        static func runIfRequested(in window: UIWindow) {
            guard let target = UserDefaults.standard.string(forKey: "WBEngineProbe"), let url = URL(string: target)
            else { return }
            log("WKWebView before dlopen: \(NSClassFromString("WKWebView") != nil)")
            log("available: \(WebKitRuntime.isAvailable), loaded from: \(WebKitRuntime.loadedPath ?? "already loaded")")
            guard let configurationClass = WebKitRuntime.configuration, let webViewClass = WebKitRuntime.webView
            else {
                log("FAILED: WebKit classes not found")
                return
            }
            let configuration = configurationClass.init()
            let webView = webViewClass.init(frame: window.bounds, configuration: configuration)
            guard let view = webView as? UIView else {
                log("FAILED: WKWebView is not a UIView")
                return
            }
            let probe = WebKitProbe(webView: webView)
            current = probe
            webView.navigationDelegate = probe
            view.isUserInteractionEnabled = false
            window.insertSubview(view, at: 0)
            log("created \(type(of: webView)); loading \(url)")
            webView.load(URLRequest(url: url))
        }

        private init(webView: WebKitWebView) {
            self.webView = webView
        }

        private static func log(_ message: String) {
            print("[WebKitProbe] \(message)")
        }

        func webView(_ webView: WebKitWebView, didFinishNavigation navigation: AnyObject?) {
            let elapsed = Int((CACurrentMediaTime() - started) * 1000)
            Self.log(
                "finished in \(elapsed) ms; title property: \(webView.title ?? "nil"); URL: \(webView.url?.absoluteString ?? "nil")"
            )
            webView.evaluateJavaScript("document.title + ' | ' + navigator.userAgent") { result, error in
                Self.log("evaluateJavaScript: \(result ?? "nil") error: \(error.map { "\($0)" } ?? "none")")
                (webView as? UIView)?.removeFromSuperview()
                Self.current = nil
            }
        }

        func webView(
            _ webView: WebKitWebView, didFailProvisionalNavigation navigation: AnyObject?, withError error: any Error
        ) {
            Self.log("FAILED provisional: \(error)")
        }
    }
#endif

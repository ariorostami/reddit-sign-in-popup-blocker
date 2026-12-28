import WebKit

#if os(iOS)
import UIKit
import SafariServices
typealias PlatformViewController = UIViewController
#elseif os(macOS)
import Cocoa
import SafariServices
typealias PlatformViewController = NSViewController
#endif

let extensionBundleIdentifier = "com.ariorostami.redditpopupblocker.Extension"

class ViewController: PlatformViewController, WKNavigationDelegate, WKScriptMessageHandler {

    @IBOutlet var webView: WKWebView!

    override func viewDidLoad() {
        super.viewDidLoad()

        self.webView.navigationDelegate = self

#if os(iOS)
        // Small phones and large text sizes need to scroll.
        self.webView.scrollView.alwaysBounceVertical = false
        NotificationCenter.default.addObserver(self, selector: #selector(updateGuide), name: UIApplication.didBecomeActiveNotification, object: nil)
#endif

        self.webView.configuration.userContentController.add(self, name: "controller")

        self.webView.loadFileURL(Bundle.main.url(forResource: "Main", withExtension: "html")!, allowingReadAccessTo: Bundle.main.resourceURL!)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
#if os(iOS)
        updateGuide()
#elseif os(macOS)
        webView.evaluateJavaScript("show('mac')")

        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: extensionBundleIdentifier) { (state, error) in
            guard let state = state, error == nil else {
                // Insert code to inform the user that something went wrong.
                return
            }

            DispatchQueue.main.async {
                if #available(macOS 13, *) {
                    webView.evaluateJavaScript("show('mac', \(state.isEnabled), true)")
                } else {
                    webView.evaluateJavaScript("show('mac', \(state.isEnabled), false)")
                }
            }
        }
#endif
    }

#if os(iOS)
    @objc func updateGuide() {
        var path = "Settings → Safari → Extensions"
        if #available(iOS 18, *) { path = "Settings → Apps → Safari → Extensions" }
        guard #available(iOS 26.2, *) else {
            webView.evaluateJavaScript("showIOS(null, false, '\(path)')")
            return
        }
        // Safari reports whether the extension is on, but not whether reddit.com is allowed.
        SFSafariExtensionManager.getStateOfExtension(withIdentifier: extensionBundleIdentifier) { state, _ in
            let enabled = state.map { String($0.isEnabled) } ?? "null"
            DispatchQueue.main.async {
                self.webView.evaluateJavaScript("showIOS(\(enabled), true, '\(path)')")
            }
        }
    }
#endif

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
#if os(macOS)
        if (message.body as! String != "open-preferences") {
            return
        }

        SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionBundleIdentifier) { error in
            guard error == nil else {
                // Insert code to inform the user that something went wrong.
                return
            }

            DispatchQueue.main.async {
                NSApp.terminate(self)
            }
        }
#elseif os(iOS)
        guard message.body as? String == "open-settings", #available(iOS 26.2, *) else { return }
        SFSafariSettings.openExtensionsSettings(forIdentifiers: [extensionBundleIdentifier]) { error in
            guard error != nil else { return }
            // Fall back to the written steps.
            self.webView.evaluateJavaScript("showIOS(null, false, 'Settings → Apps → Safari → Extensions')")
        }
#endif
    }

}

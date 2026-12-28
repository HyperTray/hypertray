import SwiftUI
import WebKit

/// Render the HyperTray logo, including its two independently animated lenses.
struct AnimatedLogo: View {
    private static let still = AppResources.url(forResource: "hyper-logo-animated", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        ZStack {
            if let still = Self.still {
                Image(nsImage: still).resizable().accessibilityHidden(true)
            }
            LogoAnimation()
        }
        .allowsHitTesting(false)
    }
}

private struct LogoAnimation: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastReduceMotion: Bool?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.alphaValue = 1
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = false
        configuration.defaultWebpagePreferences = preferences
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.alphaValue = 0
        view.navigationDelegate = context.coordinator
        view.underPageBackgroundColor = .clear
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.lastReduceMotion != reduceMotion else { return }
        context.coordinator.lastReduceMotion = reduceMotion
        guard let url = AppResources.url(forResource: "hyper-logo-animated", withExtension: "svg"),
              let svg = try? String(contentsOf: url, encoding: .utf8) else { return }
        let motion = reduceMotion ? ".lens-large, .lens-small { animation: none !important; }" : ""
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html, body { margin: 0; width: 100%; height: 100%; overflow: hidden; background: #0b0d15; }
        svg { display: block; width: 100%; height: 100%; } \(motion)</style></head><body>\(svg)</body></html>
        """
        view.loadHTMLString(html, baseURL: nil)
    }
}

import SwiftUI
import WebKit

// Sends the key events MV/MZ already listen for.
private let keyShim = """
window.__key = function(code, down) {
  var e = new KeyboardEvent(down ? 'keydown' : 'keyup', { bubbles: true, cancelable: true });
  Object.defineProperty(e, 'keyCode', { get: function() { return code; } });
  document.dispatchEvent(e);
};
"""

final class WebModel: ObservableObject {
    let webView: WKWebView

    init(game: Game, addons: [String]) {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(GameSchemeHandler(root: game.root, addons: addons), forURLScheme: "rpgm")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(
            WKUserScript(source: keyShim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        if #available(iOS 16.4, *) { webView.isInspectable = true }

        // Stable origin per game (FNV-1a), so each game keeps its own saves.
        let id = game.name.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        webView.load(URLRequest(url: URL(string: "rpgm://g\(String(id, radix: 16))/index.html")!))
    }

    func key(_ code: Int, _ down: Bool) {
        webView.evaluateJavaScript("window.__key && window.__key(\(code), \(down))")
    }
}

struct WebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct PadButton: View {
    let label: String
    let code: Int
    let model: WebModel
    @State private var pressed = false

    var body: some View {
        Text(label)
            .font(.headline)
            .foregroundColor(.white)
            .frame(width: 52, height: 52)
            .background(Color.white.opacity(pressed ? 0.45 : 0.2), in: Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true; model.key(code, true) } }
                .onEnded { _ in pressed = false; model.key(code, false) })
            .onDisappear { if pressed { pressed = false; model.key(code, false) } }
    }
}

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: WebModel
    @State private var showPad = true

    init(game: Game, addons: [String]) {
        _model = StateObject(wrappedValue: WebModel(game: game, addons: addons))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            WebView(webView: model.webView).ignoresSafeArea()
            VStack {
                HStack {
                    Button("Close") { dismiss() }
                    Spacer()
                    Button(showPad ? "Hide pad" : "Show pad") { showPad.toggle() }
                }
                Spacer()
                if showPad {
                    HStack(alignment: .bottom) {
                        VStack(spacing: 0) {
                            PadButton(label: "▲", code: 38, model: model)
                            HStack(spacing: 52) {
                                PadButton(label: "◀", code: 37, model: model)
                                PadButton(label: "▶", code: 39, model: model)
                            }
                            PadButton(label: "▼", code: 40, model: model)
                        }
                        Spacer()
                        PadButton(label: "Dash", code: 16, model: model)
                        PadButton(label: "Menu", code: 88, model: model)
                        PadButton(label: "OK", code: 90, model: model)
                    }
                }
            }
            .padding()
        }
        .statusBarHidden()
    }
}

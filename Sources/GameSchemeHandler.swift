import WebKit

/// Serves one game folder as rpgm://<game-id>/ and injects enabled add-ons as real plugins.
final class GameSchemeHandler: NSObject, WKURLSchemeHandler {
    private let root: URL
    private let addons: [String]   // file names inside Documents/Addons
    private let prefix = "__addon__"

    init(root: URL, addons: [String]) {
        self.root = root
        self.addons = addons
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        var path = String(url.path.drop(while: { $0 == "/" }))
        if path.isEmpty { path = "index.html" }

        guard var data = load(path) else {
            print("Missing file: \(path)")
            respond(task, url, 404, Data(), "text/plain")
            return
        }

        if path.lowercased() == "js/plugins.js" {
            data.append(Data(pluginEntries().utf8))
        }

        let type = mime((path as NSString).pathExtension.lowercased())

        // Byte ranges, used by video and some audio elements.
        if let range = task.request.value(forHTTPHeaderField: "Range"),
           range.hasPrefix("bytes="), !data.isEmpty {
            let parts = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
            if parts.count == 2, let start = Int(parts[0]), start >= 0, start < data.count {
                let end = max(start, min(Int(parts[1]) ?? data.count - 1, data.count - 1))
                respond(task, url, 206, data.subdata(in: start..<(end + 1)), type,
                        ["Content-Range": "bytes \(start)-\(end)/\(data.count)"])
                return
            }
        }
        respond(task, url, 200, data, type)
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private func respond(_ task: WKURLSchemeTask, _ url: URL, _ status: Int, _ data: Data,
                         _ type: String, _ extra: [String: String] = [:]) {
        var headers = ["Content-Type": type, "Content-Length": "\(data.count)",
                       "Accept-Ranges": "bytes", "Cache-Control": "no-store"]
        headers.merge(extra) { _, new in new }
        let response = HTTPURLResponse(url: url, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private func load(_ path: String) -> Data? {
        let marker = "js/plugins/" + prefix
        if path.hasPrefix(marker) {
            let file = String(path.dropFirst(marker.count))
            guard addons.contains(file) else { return nil }
            return try? Data(contentsOf: Library.addonsDir.appendingPathComponent(file))
        }
        if let url = resolve(path) { return try? Data(contentsOf: url) }

        // Try the other audio format. Ogg decoding needs a recent iOS (18.4+).
        let swaps = ["m4a": "ogg", "ogg": "m4a", "rpgmvm": "rpgmvo", "rpgmvo": "rpgmvm"]
        let ns = path as NSString
        if let other = swaps[ns.pathExtension.lowercased()],
           let url = resolve(ns.deletingPathExtension + "." + other) {
            return try? Data(contentsOf: url)
        }
        return nil
    }

    /// Case-insensitive lookup that cannot leave the game folder.
    private func resolve(_ path: String) -> URL? {
        var current = root
        for part in path.split(separator: "/").map(String.init) {
            if part == ".." { return nil }
            let names = (try? FileManager.default.contentsOfDirectory(atPath: current.path)) ?? []
            guard let match = names.first(where: { $0 == part })
                    ?? names.first(where: { $0.caseInsensitiveCompare(part) == .orderedSame })
            else { return nil }
            current.appendPathComponent(match)
        }
        return current
    }

    private func pluginEntries() -> String {
        addons.map { file in
            let name = prefix + (file as NSString).deletingPathExtension
            let entry: [String: Any] = ["name": name, "status": true,
                                        "description": "", "parameters": [String: String]()]
            let json = (try? JSONSerialization.data(withJSONObject: entry))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            return "\n;$plugins.push(\(json));"
        }.joined()
    }

    private func mime(_ ext: String) -> String {
        ["html": "text/html", "js": "text/javascript", "json": "application/json",
         "css": "text/css", "png": "image/png", "jpg": "image/jpeg", "webp": "image/webp",
         "ogg": "audio/ogg", "m4a": "audio/mp4", "mp4": "video/mp4", "webm": "video/webm",
         "wasm": "application/wasm", "ttf": "font/ttf", "otf": "font/otf",
         "woff": "font/woff", "woff2": "font/woff2"][ext] ?? "application/octet-stream"
    }
}

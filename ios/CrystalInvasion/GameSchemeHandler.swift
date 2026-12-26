import UniformTypeIdentifiers
import WebKit

/// Serves the game from inside the app at crystalinvasion://localhost/... Nothing goes online. The page gets an address
/// of its own, so its saved game and scores are kept, just as in a browser.
@MainActor
final class GameSchemeHandler: NSObject, WKURLSchemeHandler {
    private let root: URL = Bundle.main.bundleURL.appendingPathComponent("Game", isDirectory: true)

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        let file = root.appendingPathComponent(String(path.dropFirst())).standardizedFileURL
        let inside = file.path.hasPrefix(root.standardizedFileURL.path + "/")
        guard inside, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            let missing = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1",
                                          headerFields: ["Content-Type": "text/plain"])!
            urlSchemeTask.didReceive(missing)
            urlSchemeTask.didReceive(Data())
            urlSchemeTask.didFinish()
            return
        }
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let type = mime.hasPrefix("text/") || mime == "application/javascript" ? mime + "; charset=utf-8" : mime
        let headers = ["Content-Type": type, "Content-Length": String(data.count), "Cache-Control": "no-cache"]
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Every answer above is given at once, so there is never anything left to stop.
    }
}

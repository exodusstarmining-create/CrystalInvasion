import Foundation

/// A copy of the game's saved progress and settings, kept by the app itself.
///
/// The game saves in the web page's own storage, which iOS normally keeps. Should that storage ever be cleared,
/// the page puts this copy back when it opens. The page sends a fresh copy each time the game goes to the
/// background. The file lives in the app's own folder, so it is part of the phone's iCloud or computer backup.
enum SaveBackup {
    private static var file: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return dir.appendingPathComponent("crystal-invasion-save.json")
    }

    static func write(_ data: [String: Any]) {
        guard let file = file, JSONSerialization.isValidJSONObject(data),
              let json = try? JSONSerialization.data(withJSONObject: data, options: []) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? json.write(to: file, options: .atomic)
    }

    /// The copy as JavaScript (a JSON object), or "null" when there is none yet.
    static func asJavaScript() -> String {
        guard let file = file, let json = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: json), object is [String: Any],
              let text = String(data: json, encoding: .utf8) else { return "null" }
        return text
    }
}

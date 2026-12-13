import Foundation

enum AppShortcut {
    static func isApplication(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "app" else { return false }
        let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return info?.isDirectory == true && info?.isSymbolicLink != true
    }

    static func name(_ url: URL) -> String {
        guard isApplication(url) else { return url.lastPathComponent }
        var stem = url.deletingPathExtension().lastPathComponent
        while stem.utf8.count > 248 { stem.removeLast() }
        return stem + ".alias"
    }

    static func save(_ app: URL, to destination: URL) throws {
        // A genuine Finder alias works when dragged back to Finder, too.
        let data = try app.bookmarkData(options: [.suitableForBookmarkFile],
                                        includingResourceValuesForKeys:nil, relativeTo:nil)
        try URL.writeBookmarkData(data, to:destination)
    }

    static func resolve(_ url: URL) -> URL? {
        guard url.pathExtension.lowercased() == "alias",
              (try? url.resourceValues(forKeys:[.isAliasFileKey]).isAliasFile) == true,
              let target = try? URL(resolvingAliasFileAt:url,options:[.withoutUI,.withoutMounting]),
              isApplication(target) else { return nil }
        return target
    }
}

struct Item: Equatable {
    let url: URL
    let added: Date
    let folder: Bool
    let package: Bool
    let link: Bool
    let application: URL?
    var name: String { url.lastPathComponent }
    func label(extensions: Bool) -> String {
        if application != nil { return url.deletingPathExtension().lastPathComponent }
        if folder || extensions || name.hasPrefix(".") { return name }
        return (name as NSString).deletingPathExtension
    }
    init(_ url: URL) throws {
        self.url = url
        let v = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
            .addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey])
        link = v.isSymbolicLink == true
        application = link ? nil : AppShortcut.resolve(url)
        package = v.isPackage == true
        folder = v.isDirectory == true && !link && !package
        added = v.addedToDirectoryDate ?? v.creationDate ?? v.contentModificationDate ?? .distantPast
    }
}

enum Payload {
    case file(URL)
    case bytes(Data, String)
    var name: String {
        switch self { case .file(let u): return AppShortcut.name(u)
        case .bytes(_, let s): return s }
    }
}

enum Decision { case both, replace, stop, skip }
struct StoreProblem: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

/// All programmatic writes are scoped to this app's two private directories.
final class BoxStore {
    let root: URL
    let staging: URL
    private let fm = FileManager.default
    init(base: URL) throws {
        let home = base.standardizedFileURL.resolvingSymlinksInPath()
        root = home.appendingPathComponent("Box", isDirectory: true)
        staging = home.appendingPathComponent("Transfers", isDirectory: true)
        for dir in [root, staging] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard (try dir.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true
              else { throw StoreProblem(L("Unsafe path")) }
        }
    }

    static func live() throws -> BoxStore {
        let app = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
        #if MENU_ACCESS
        let name = "BarBox Menus"
        #else
        let name = "BarBox"
        #endif
        return try BoxStore(base: app.appendingPathComponent(name, isDirectory: true))
    }

    static func inside(_ path: URL, _ parent: URL) -> Bool {
        let p = path.standardizedFileURL.resolvingSymlinksInPath().path
        let q = parent.standardizedFileURL.resolvingSymlinksInPath().path
        return p == q || p.hasPrefix(q == "/" ? "/" : q + "/")
    }

    func valid(_ dir: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return Self.inside(dir, root) && fm.fileExists(atPath: dir.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    func contents(_ dir: URL) throws -> [Item] {
        guard valid(dir) else { throw StoreProblem(L("Unsafe path")) }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
                                      .addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey]
        return try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)
            .filter { $0.lastPathComponent != ".DS_Store" && $0.lastPathComponent != ".localized" }
            .compactMap { try? Item($0) }
            .sorted { a,b in a.added != b.added ? a.added > b.added :
                a.name.localizedStandardCompare(b.name) == .orderedAscending }
    }

    // lstat-like check includes broken symlinks, so a collision can never follow one.
    func exists(_ u: URL) -> Bool {
        (try? fm.attributesOfItem(atPath: u.path)) != nil
    }
    func available(_ u: URL, directory: Bool = false) -> URL {
        if !exists(u) { return u }
        let ext = directory || u.pathExtension.isEmpty ? "" : "." + u.pathExtension
        let base = String(u.lastPathComponent.dropLast(ext.count))
        var i = 2
        while true {
            var stem = base
            let suffix = " \(i)" + ext
            while !stem.isEmpty && stem.utf8.count + suffix.utf8.count > 255 { stem.removeLast() }
            let candidate = u.deletingLastPathComponent().appendingPathComponent(stem + suffix)
            if !exists(candidate) { return candidate }
            i += 1
        }
    }
    func destination(_ payload: Payload, in folder: URL) throws -> URL {
        let name = payload.name
        guard valid(folder), !["", ".", "..", ".DS_Store", ".localized"].contains(name),
              !name.contains("/"), !name.contains("\0") else { throw StoreProblem(L("Unsafe path")) }
        let out = folder.appendingPathComponent(name)
        if case .file(let u) = payload {
            guard (try u.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true,
                  !Self.inside(folder, u), !Self.inside(staging, u) else { throw StoreProblem(L("Unsafe path")) }
        }
        return out
    }

    func temporaryDirectory() throws -> URL {
        let folder = staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    /// Copy away from the visible directory. A failed transfer never truncates an existing file.
    func write(_ payload: Payload, in folder: URL, choice: Decision = .both) throws -> URL? {
        var out = try destination(payload, in: folder)
        var replace = false
        if exists(out) {
            switch choice {
            case .skip, .stop: return nil
            case .both:
                var dir = false
                if case .file(let url) = payload { dir = (try? Item(url).folder) ?? false }
                out = available(out, directory: dir)
            case .replace:
                if case .file(let source) = payload, Self.inside(source, out) {
                    throw StoreProblem(L("Unsafe path"))
                }
                replace = true
            }
        }
        let temp = try temporaryDirectory()
        defer { try? fm.removeItem(at: temp) }
        let incoming = temp.appendingPathComponent("payload")
        switch payload {
        case .file(let u) where AppShortcut.isApplication(u):
            try AppShortcut.save(u, to:incoming)
        case .file(let u): try fm.copyItem(at: u, to: incoming)
        case .bytes(let d, _): try d.write(to: incoming, options: [.withoutOverwriting])
        }
        guard valid(folder) else { throw StoreProblem(L("Unsafe path")) }
        if replace && exists(out) {
            // Keep the previous version recoverable in the system Trash; never unlink it.
            var trashed: NSURL?
            try fm.trashItem(at: out, resultingItemURL: &trashed)
            do { try fm.moveItem(at: incoming, to: out) }
            catch {
                if let original = trashed as URL?, !exists(out) { try? fm.moveItem(at: original, to: out) }
                throw error
            }
        } else {
            try fm.moveItem(at: incoming, to: out)
        }
        return out
    }

    func discard(_ url: URL) throws {
        guard valid(url.deletingLastPathComponent()), url.standardizedFileURL.path != root.path
        else { throw StoreProblem(L("Unsafe path")) }
        try fm.trashItem(at: url, resultingItemURL: nil)
    }
}

enum ClipFormat {
    static func webLink(_ input: String, stamp: String) -> Payload? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme), let host = url.host, !host.isEmpty,
              let data = try? PropertyListSerialization.data(fromPropertyList: ["URL": url.absoluteString],
                                                          format: .xml, options: 0) else { return nil }
        let safe = String(host.prefix(75)).replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return .bytes(data, "\(safe) · \(stamp).webloc")
    }
    static func text(_ string: String, stamp: String) -> Payload {
        webLink(string, stamp: stamp) ?? .bytes(Data(string.utf8), "\(L("Text")) \(stamp).txt")
    }
    static let types: [(String,String)] = [
        ("public.png","png"), ("public.jpeg","jpg"), ("com.compuserve.gif","gif"),
        ("public.heic","heic"), ("public.heif","heif"), ("org.webmproject.webp","webp"),
        ("public.webp","webp"), ("public.tiff","tiff"), ("com.adobe.pdf","pdf"),
        ("public.mp3","mp3"), ("public.mpeg-4-audio","m4a"), ("com.apple.m4a-audio","m4a"),
        ("com.microsoft.waveform-audio","wav"), ("public.aiff-audio","aiff"),
        ("public.aifc-audio","aifc"), ("com.apple.coreaudio-format","caf"),
        ("org.xiph.flac","flac"), ("public.aac-audio","aac"), ("public.html","html"), ("public.rtf","rtf")
    ]
}

import AppKit
import UniformTypeIdentifiers

enum Board {
    static let dragTypes = [NSPasteboard.PasteboardType.fileURL, .URL, .string, .png, .tiff, .pdf, .rtf, .html]
        + ClipFormat.types.map { NSPasteboard.PasteboardType($0.0) }
        + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static func canRead(_ p: NSPasteboard) -> Bool {
        guard let types = p.types else { return false }
        return !Set(types).isDisjoint(with: dragTypes)
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f.string(from: Date())
    }

    static func objects(_ pb: NSPasteboard) -> [Payload] {
        let files = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return files.map { .file($0) } }
        let date = stamp()
        let result = (pb.pasteboardItems ?? []).compactMap { read($0, date: date) }
        if !result.isEmpty { return result }
        if let text = pb.string(forType: .string), !text.isEmpty { return [ClipFormat.text(text, stamp: date)] }
        if let tiff = NSImage(pasteboard: pb)?.tiffRepresentation {
            return [.bytes(tiff, "\(L("Image")) \(date).tiff")]
        }
        return []
    }

    private static func read(_ item: NSPasteboardItem, date: String) -> Payload? {
        // Prefer original bytes to derived TIFF images or rich-text fallbacks.
        let types = item.types
        let rich: [NSPasteboard.PasteboardType] = [.html,.rtf]
        for (type, ext) in ClipFormat.types {
            let t = NSPasteboard.PasteboardType(type)
            if rich.contains(t) || !types.contains(t) { continue }
            if let d = item.data(forType: t), !d.isEmpty {
                let base = UTType(type)?.conforms(to:.image) == true ? L("Image") :
                    (ext == "pdf" ? "PDF" : L("Audio"))
                return .bytes(d, "\(base) \(date).\(ext)")
            }
        }
        for t in types {
            if let type = UTType(t.rawValue), type.conforms(to: .audio),
               let ext = type.preferredFilenameExtension, let d = item.data(forType: t), !d.isEmpty {
                return .bytes(d, "\(L("Audio")) \(date).\(ext)")
            }
        }
        if let url = item.string(forType: .URL), let clip = ClipFormat.webLink(url, stamp: date) { return clip }
        if let s = item.string(forType: .string), !s.isEmpty {
            if let link = ClipFormat.webLink(s, stamp: date) { return link }
            if let preferred = types.first(where: { rich.contains($0) || $0 == .string }), preferred == .string {
                return ClipFormat.text(s, stamp: date)
            }
        }
        for t in rich {
            if let data = item.data(forType: t), !data.isEmpty {
                return .bytes(data, "\(L("Text")) \(date).\(t == .html ? "html" : "rtf")")
            }
        }
        if let text = item.string(forType: .string), !text.isEmpty { return ClipFormat.text(text,stamp:date) }
        return nil
    }
}

final class TransferQueue {
    private struct Job {
        var items: ArraySlice<Payload>
        let folder: URL
        var results: [URL] = []
    }
    private let store: BoxStore
    private let worker = DispatchQueue(label: "barbox.transfers", qos: .userInitiated)
    private var jobs: [Job] = []
    private var active = false
    private var promisesPending = 0
    var busy: Bool { active || promisesPending > 0 }
    var choose: (String) -> Decision = { _ in .both }
    var failure: (Error) -> Void = { _ in }
    var finished: (URL, [URL]) -> Void = { _,_ in }
    var changed: () -> Void = {}
    init(_ store: BoxStore) { self.store = store }

    @discardableResult
    func accept(_ board: NSPasteboard, folder: URL) -> Bool {
        if board.types?.contains(.fileURL) != true,
           let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
             as? [NSFilePromiseReceiver], !promises.isEmpty {
            do {
                let temp = try store.temporaryDirectory()
                for receiver in promises {
                    let count = max(1, receiver.fileTypes.count)
                    promisesPending += count
                    changed()
                    receiver.receivePromisedFiles(atDestination: temp, options: [:], operationQueue: .main) {
                        [weak self] url, error in
                        guard let self else { return }
                        self.promisesPending = max(0, self.promisesPending - 1)
                        if let error { self.failure(error) }
                        else if BoxStore.inside(url, temp) { self.enqueue([.file(url)], folder: folder) }
                        else { self.failure(StoreProblem(L("Unsafe path"))) }
                        self.changed()
                    }
                }
                return true
            } catch { failure(error); return false }
        }
        let items = Board.objects(board)
        guard !items.isEmpty else { return false }
        enqueue(items, folder: folder)
        return true
    }

    func enqueue(_ items: [Payload], folder: URL) {
        guard !items.isEmpty else { return }
        jobs.append(Job(items: items[...], folder: folder))
        if !active { active = true; changed(); next() }
    }

    private func cleanPromise(_ p: Payload) {
        guard case .file(let u) = p, BoxStore.inside(u, store.staging),
              u.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == store.staging.path
        else { return }
        let parent = u.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: u)
        // rmdir succeeds only when no other provider has written here.
        _ = rmdir(parent.path)
    }
    private func next() {
        guard !jobs.isEmpty else { active = false; changed(); return }
        guard let payload = jobs[0].items.popFirst() else {
            let done = jobs.removeFirst()
            finished(done.folder, done.results)
            later()
            return
        }
        let folder = jobs[0].folder
        let token: URL?
        if case .file(let url) = payload, url.startAccessingSecurityScopedResource() { token = url }
        else { token = nil }
        do {
            let target = try store.destination(payload, in: folder)
            let choice = store.exists(target) ? choose(payload.name) : Decision.both
            if choice == .stop || choice == .skip {
                token?.stopAccessingSecurityScopedResource()
                cleanPromise(payload)
                if choice == .stop {
                    jobs[0].items.forEach(cleanPromise)
                    jobs[0].items = []
                }
                later()
                return
            }
            worker.async { [self] in
                let result = Result { try store.write(payload, in: folder, choice: choice) }
                token?.stopAccessingSecurityScopedResource()
                DispatchQueue.main.async { [self] in
                    switch result {
                    case .success(let u): if let u { jobs[0].results.append(u) }
                    case .failure(let error): failure(error)
                    }
                    cleanPromise(payload)
                    later()
                }
            }
        } catch {
            token?.stopAccessingSecurityScopedResource()
            failure(error)
            cleanPromise(payload)
            later()
        }
    }
    private func later() { DispatchQueue.main.async { [weak self] in self?.next() } }
}

final class DirectoryObserver {
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    func watch(_ url: URL, changed: @escaping () -> Void) {
        source?.cancel()
        pending?.cancel()
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let monitor = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write,.rename,.delete,.attrib,.extend,.revoke], queue: .main)
        monitor.setCancelHandler { close(fd) }
        monitor.setEventHandler { [weak self] in
            self?.pending?.cancel()
            let next = DispatchWorkItem(block: changed)
            self?.pending = next
            DispatchQueue.main.asyncAfter(deadline: .now()+0.16, execute: next)
        }
        source = monitor
        monitor.resume()
    }
    deinit { source?.cancel(); pending?.cancel() }
}

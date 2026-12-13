import SwiftUI
import AppKit
import ServiceManagement

enum WindowSize: Int, CaseIterable {
    case small, medium, large
    var dimensions: NSSize {
        switch self {
        case .small: return .init(width: 494, height: 296)
        case .medium: return .init(width: 730, height: 368)
        case .large: return .init(width: 936, height: 514)
        }
    }
    var title: String { L(["Small","Medium","Large"][rawValue]) }
}

final class Preferences: ObservableObject {
    private let defaults = UserDefaults.standard
    private let keys = HotKeys()
    private var monitor: Any?
    var changed: () -> Void = {}
    var global: (UInt32) -> Void = { _ in }
    @Published var grid: Bool { didSet { defaults.set(grid,forKey:"grid") } }
    @Published var size: Int { didSet { save(size,"size") } }
    @Published var appearance: Int { didSet { save(appearance,"appearance") } }
    @Published var solid: Bool { didSet { save(solid,"solid") } }
    @Published var pinned: Bool { didSet { save(pinned,"pinned") } }
    @Published var extensions: Bool { didSet { save(extensions,"extensions") } }
    @Published var login = false
    @Published var loginMessage = ""
    @Published var shortcuts: [Shortcut?]
    @Published var failed: [Int] = []
    @Published var recording: Int?
    var windowSize: WindowSize { WindowSize(rawValue:size) ?? .medium }
    var theme: NSAppearance? {
        switch appearance { case 1:return NSAppearance(named:.aqua)
        case 2:return NSAppearance(named:.darkAqua)
        default:return nil }
    }
    private func save(_ value:Any,_ key:String) { defaults.set(value,forKey:key); changed() }

    init() {
        let d = UserDefaults.standard
        d.register(defaults:["grid":true,"size":1,"extensions":true])
        grid = d.bool(forKey:"grid")
        size = d.integer(forKey:"size")
        appearance = d.integer(forKey:"appearance")
        solid = d.bool(forKey:"solid")
        pinned = d.bool(forKey:"pinned")
        extensions = d.bool(forKey:"extensions")
        let data = d.data(forKey:"hotkeys") ?? Data()
        let saved = try? JSONDecoder().decode([Shortcut?].self,from:data)
        shortcuts = saved?.count == 2 ? saved! : [.toggle,.zoom]
        keys.onKey = { [weak self] id in self?.global(id) }
        failed = keys.bind(shortcuts)
    }

    func refreshLogin() {
        let status = SMAppService.mainApp.status
        login = status == .enabled || status == .requiresApproval
        loginMessage = status == .requiresApproval ? L("Allow BarBox in Login Items.") : ""
    }
    func setLogin(_ enabled:Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLogin()
        } catch { refreshLogin(); loginMessage = error.localizedDescription }
    }

    func listen(_ index:Int) {
        stopRecording()
        recording = index
        keys.reset()
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, self.recording != nil else { return event }
            if event.keyCode == 53 { self.stopRecording() }
            else if event.keyCode == 51 || event.keyCode == 117 {
                self.shortcuts[index] = nil; self.stopRecording()
            } else if let key = Shortcut.recording(event) {
                if let other = self.shortcuts[1-index], other.flags == key.flags && other.code == key.code {
                    NSSound.beep()
                } else { self.shortcuts[index] = key; self.stopRecording() }
            } else { NSSound.beep() }
            return nil
        }
    }
    func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        recording = nil
        failed = keys.bind(shortcuts)
        if let data = try? JSONEncoder().encode(shortcuts) { defaults.set(data,forKey:"hotkeys") }
    }
}

struct PreferencesView: View {
    @ObservedObject var prefs: Preferences
    let reveal: () -> Void
    var body: some View {
        Form {
            Section {
                Picker(L("Window size"),selection:$prefs.size) {
                    ForEach(WindowSize.allCases,id:\.rawValue) { s in Text(s.title).tag(s.rawValue) }
                }.pickerStyle(.segmented)
                Picker(L("Appearance"),selection:$prefs.appearance) {
                    Text(L("System")).tag(0); Text(L("Light")).tag(1); Text(L("Dark")).tag(2)
                }.pickerStyle(.segmented)
                Toggle(L("Translucent background"),isOn:Binding(
                    get:{ !prefs.solid },set:{prefs.solid = !$0}))
                Toggle(L("Keep the box open"),isOn:$prefs.pinned)
                Toggle(L("Show file extensions"),isOn:$prefs.extensions)
                Toggle(L("Open at login"),isOn:Binding(get:{prefs.login},set:prefs.setLogin))
                if !prefs.loginMessage.isEmpty {
                    HStack {
                        Text(prefs.loginMessage).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Login Items")) { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
            }
            Section(L("Global shortcuts")) {
                ForEach(0..<2,id:\.self) { i in
                    HStack {
                        Text(i == 0 ? L("Show or hide") : L("Maximize or restore"))
                        Spacer()
                        if prefs.failed.contains(i) {
                            Image(systemName:"exclamationmark.triangle.fill")
                                .foregroundStyle(.orange).help(L("Shortcut unavailable"))
                        }
                        Button {
                            if prefs.recording == i { prefs.stopRecording() } else { prefs.listen(i) }
                        } label:{
                            Text(prefs.recording == i ? "…" : (prefs.shortcuts[i]?.label ?? L("Off")))
                                .font(.system(.body,design:.rounded).weight(.medium)).frame(minWidth:62)
                        }
                    }
                }
                HStack {
                    Text(L("Use ⌘, ⌥ or ⌃ with a letter or number. ⌫ clears."))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Reset")) { prefs.shortcuts = [.toggle,.zoom]; prefs.stopRecording() }
                }
            }
            Section {
                HStack {
                    Label(L("Stored on this Mac"),systemImage:"internaldrive")
                    Spacer()
                    Button(L("Show in Finder"),action:reveal)
                }
            }
        }
        .formStyle(.grouped).toggleStyle(.switch).frame(width:490,height:538)
        .onAppear { prefs.refreshLogin() }
    }
}

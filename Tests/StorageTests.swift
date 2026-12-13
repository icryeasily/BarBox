import Foundation
import AppKit

enum Failure: Error { case assertion(String) }
@main
struct StorageTests {
    static var count = 0
    static func check(_ condition: @autoclosure () throws -> Bool,_ name:String) throws {
        if try !condition() { throw Failure.assertion(name) }
        count += 1
        print("OK",name)
    }
    static func main() throws {
        try verifyExtensions()
        let screen = CGRect(x:0,y:0,width:1470,height:956)
        let area = CGRect(x:0,y:90,width:1470,height:833)
        let sz = CGSize(width:730,height:378)
        let left = Placement(screen:screen,available:area,bar:.zero,preferred:sz,maximized:false,thickness:33)
        let aligned = Placement(screen:screen,available:area,bar:CGRect(x:872,y:923,width:38,height:33),preferred:sz,maximized:false,thickness:33)
        try check(left.frame.midX > 735,"fallback while menu extra loads")
        try check(aligned.frame.origin.x == 526 && aligned.frame.maxY == 922,"anchor to actual status item")
        try check(aligned.arrow + aligned.frame.minX == 891,"arrow points to menu icon")
        let extreme = Placement(screen:screen,available:area,bar:CGRect(x:1330,y:923,width:38,height:33),preferred:sz,maximized:false,thickness:33)
        try check(extreme.frame.maxX == 1462 && extreme.arrow + extreme.frame.minX == 1349,"right edge clamp keeps anchor")
        let otherScreen = Placement(screen:screen.offsetBy(dx:-1470,dy:80),available:area.offsetBy(dx:-1470,dy:80),bar:CGRect(x:-598,y:1003,width:38,height:33),preferred:sz,maximized:false,thickness:33)
        try check(otherScreen.frame.origin.x == -944 && otherScreen.frame.maxY == 1002,"secondary screen with negative origin")
        let content = CGRect(x:0,y:42,width:730,height:216)
        try check(PullTarget.canDrop(point:CGPoint(x:310,y:160),content:content),"release inside shelf destination")
        try check(!PullTarget.canDrop(point:CGPoint(x:310,y:270),content:content),"cancel over app strip")
        try check(!PullTarget.canDrop(point:CGPoint(x:-1,y:160),content:content),"cancel outside")
        try check(!PullTarget.canDrop(point:CGPoint(x:310,y:28),content:content),"cancel over footer")
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("BarBoxTests-" + UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:scratch) }
        let base = scratch.appendingPathComponent("TestApp",isDirectory:true)
        let store = try BoxStore(base:base)
        let root = store.root
        try check(store.contents(root).isEmpty,"starts empty")
        let fixture = scratch.appendingPathComponent("Vídeo de prueba.mov")
        let original = Data([0,5,21,0,9,255])
        try original.write(to:fixture)
        let copied = try store.write(.file(fixture),in:root)!
        try check(try Data(contentsOf:copied) == original,"byte exact copy")
        try check(try Data(contentsOf:fixture) == original,"copy preserves source")
        let keep = try store.write(.file(fixture),in:root)!
        try check(keep.lastPathComponent == "Vídeo de prueba 2.mov","Keep Both preserves extension")
        try check(try store.write(.file(fixture),in:root,choice:.skip) == nil,"skip")
        try check(try store.write(.file(fixture),in:root,choice:.stop) == nil,"stop")
        try check(try store.contents(root).count == 2,"no duplicate on skip/stop")
        let dir = scratch.appendingPathComponent("Version.1",isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        try original.write(to:dir.appendingPathComponent("file.txt"))
        let dirCopy = try store.write(.file(dir),in:root)!
        try check(try store.contents(dirCopy).count == 1,"copy directory with children")
        try check(try store.write(.file(dir),in:root)?.lastPathComponent == "Version.1 2","dotted folder name")
        try check(try Item(dirCopy).label(extensions:false) == "Version.1","folder labels")
        try check(try Item(copied).label(extensions:false) == "Vídeo de prueba","file labels")
        let text = "Hola, Jordi 👋\nSegunda línea\n"
        let saved = try store.write(ClipFormat.text(text,stamp:"2026"),in:root)!
        try check(saved.pathExtension == "txt","text extension")
        try check(try String(contentsOf:saved,encoding:.utf8) == text,"paste preserves Unicode and whitespace")
        let url = "https://example.org/a?b=1&c=2"
        let link = try store.write(ClipFormat.text(url,stamp:"2026"),in:root)!
        let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:link),format:nil) as? [String:String]
        try check(link.pathExtension == "webloc" && plist?["URL"] == url,"valid webloc property list")
        try check(ClipFormat.webLink("hello world",stamp:"a") == nil,"free text is not a link")
        try check(ClipFormat.webLink("file:///etc/hosts",stamp:"a") == nil,"no local URL actions")
        try check(ClipFormat.webLink("javascript:alert(1)",stamp:"a") == nil,"no script links")
        try check(!store.valid(scratch),"outside directory rejected")
        func reject(_ item:Payload, at directory:URL, _ label:String) throws {
            do {
                _ = try store.destination(item,in:directory)
                throw Failure.assertion(label)
            } catch is StoreProblem { try check(true,label) }
        }
        try reject(.file(base), at:root,"no recursive ancestor import")
        try reject(.file(root), at:dirCopy,"no recursive folder import")
        try reject(.bytes(original,"../escape.txt"), at:root,"no path traversal")
        let symlink = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at:symlink,withDestinationURL:dir)
        try check(!store.valid(symlink),"symlink cannot redirect a write")
        try reject(.file(symlink),at:root,"reject direct symlink")
        let calculator = URL(fileURLWithPath:"/System/Applications/Calculator.app",isDirectory:true)
        if fm.fileExists(atPath:calculator.path) {
            let alias = try store.write(.file(calculator), in:root)!
            try check(alias.lastPathComponent == "Calculator.alias", "app creates shortcut")
            try check(try alias.resourceValues(forKeys:[.isAliasFileKey]).isAliasFile == true, "genuine Finder alias")
            let appItem = try Item(alias)
            try check(appItem.application?.path == calculator.path, "app alias resolves to installed original")
            try check(appItem.label(extensions:true) == "Calculator","app label without extension")
            try check(!appItem.folder && !appItem.link, "app tile is a launcher")
            try check(try Data(contentsOf:alias).count < 32768,"app bundle not copied")
            let second = try store.write(.file(calculator), in:root)!
            try check(second.lastPathComponent == "Calculator 2.alias","alias collision handled")
            try check(try Item(second).application?.path == calculator.path,"duplicate still points to app")
            try fm.removeItem(at:second)
            try check(fm.fileExists(atPath:calculator.path),"removing the shortcut preserves the app")
        }
        let previousCount = try store.contents(root).count
        let reopened = try BoxStore(base:base)
        try check(try reopened.contents(root).count == previousCount,"persistence across launches")
        try check(try fm.contentsOfDirectory(atPath:store.staging.path).isEmpty,"staging cleaned")
        try check(try Data(contentsOf:fixture) == original,"original remains unchanged")
        try check(try Item(copied).added != .distantPast,"date added available")
        let expected = ["png","jpg","tiff","gif","heic","webp","pdf","html","rtf","m4a","wav","mp3"]
        for ext in expected { try check(ClipFormat.types.contains(where:{$0.1 == ext}),"mapped ." + ext) }
        try check(try store.contents(root).allSatisfy{ !$0.name.hasPrefix("payload") },"no temporary names in box")
        print("\(count) checks passed")
    }
}

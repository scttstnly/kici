import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: PetController?
    private var menu: StatusMenu?

    func applicationDidFinishLaunching(_ note: Notification) {
        guard let dir = SpriteLibrary.locate(), let library = SpriteLibrary(dir: dir) else {
            // no sound: a silent alert-free exit with a log line
            NSLog("kici: sprites not found (Resources/Sprites/sprites.json); run art/pack_sheets.py")
            NSApp.terminate(nil)
            return
        }
        let c = PetController(library: library)
        controller = c
        menu = StatusMenu(controller: c)
        c.start()
    }

    func applicationWillTerminate(_ note: Notification) { controller?.shutdown() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar agent: no Dock icon (Info.plist also sets LSUIElement)
app.run()

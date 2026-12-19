import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // Keep running with the window closed: OrcaSlicer sends prints to the app
  // (127.0.0.1:7126) and the menu-bar item stays. Quit from that menu or ⌘Q.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  // Dock icon clicked while the window is hidden: bring it back.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag { MainFlutterWindow.main?.showApp() }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // printerhub://printer/NAME[/files|/file/PATH] links, handled in Dart like the menu's.
  override func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls where url.scheme == "printerhub" {
      MainFlutterWindow.main?.openLink(url.absoluteString)
    }
  }

  override func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    return MainFlutterWindow.main?.dockMenu()
  }
}

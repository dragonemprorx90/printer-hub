import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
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

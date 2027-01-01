import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 1380, height: 860))
    self.contentMinSize = NSSize(width: 820, height: 560)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    VideoChannel.register(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

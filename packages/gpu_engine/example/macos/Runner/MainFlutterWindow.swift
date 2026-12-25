import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    FlutterMethodChannel(
      name: "gpu_engine_example/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { [weak self] call, result in
      guard call.method == "pixel", let at = call.arguments as? [Int], at.count == 2 else {
        return result(FlutterMethodNotImplemented)
      }
      result(self?.pixel(at[0], at[1]))
    }

    super.awakeFromNib()
  }

  /// Red, green and blue of the pixel (x, y) of what the window shows, from
  /// its content's top left corner, as the display's compositor has it — nil
  /// where it hands this app nothing of its own window.
  ///
  /// CGWindowListCreateImage is looked up by name: the newest SDKs declare it
  /// no longer, and the system has it. An app is given its own windows with
  /// no leave to record the screen.
  private func pixel(_ x: Int, _ y: Int) -> [Int]? {
    typealias Shot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let anywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let found = dlsym(anywhere, "CGWindowListCreateImage"), let content = contentView else {
      return nil
    }
    let shot = unsafeBitCast(found, to: Shot.self)
    let alone: UInt32 = 1 << 3  // kCGWindowListOptionIncludingWindow
    let bare: UInt32 = 1 << 0 | 1 << 3  // …BoundsIgnoreFraming, …BestResolution
    guard let image = shot(.null, alone, UInt32(windowNumber), bare)?.takeRetainedValue() else {
      return nil
    }
    // Its title bar is in the picture, above the content.
    let title = (frame.height - content.frame.height) * backingScaleFactor
    guard let one = image.cropping(to: CGRect(x: x, y: y + Int(title), width: 1, height: 1)) else {
      return nil
    }
    var read = [UInt8](repeating: 0, count: 4)
    let drawn = read.withUnsafeMutableBytes { bytes -> Bool in
      guard
        let on = CGContext(
          data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else {
        return false
      }
      on.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      return true
    }
    return drawn ? read.prefix(3).map(Int.init) : nil
  }
}

import Cocoa
import Metal

/// Flutter's frames on a Mac, held to as many as the GPU can be behind and
/// still be read what it was given.
///
/// 🚨★★★LETTERS BROKE WHERE THE GPU WAS FOUR FRAMES BEHIND (card
/// letters-break-in-a-virtual-old-mac, 검증/맥 2026-12-29). Impeller writes a
/// frame's glyphs, vertices and colours into one of four buffers, in turn
/// (impeller/core/host_buffer.h, kHostBufferArenaSize), and never asks whether
/// the GPU has read the one it comes round to. Every platform but this one
/// keeps it from coming round too soon: iOS hands out three drawables, Vulkan
/// waits for the frame two back, OpenGL copies as it is handed. On macOS
/// FlutterSurfaceManager waits till a frame is SCHEDULED, and nothing bounds
/// how many are. 🔬On a virtual macOS 15 the app stood up to 20 behind as it
/// started, and its letters or icons were broken 6 times in 6; held so by this,
/// 0 in 6, a release build too. On a real Mac (A18 Pro, macOS 27.2) opened
/// while another program filled the GPU, it stood 5, 7 and 12 behind and broke
/// 3 times in 3; held, 0 in 5.
/// What a glyph atlas took broken stayed broken till it was drawn again.
///
/// ⛔Not a wait for the GPU: a frame waits for the third before it alone, and
/// where the GPU keeps up that is long through — over three strokes on that
/// Mac no frame waited.
///
/// ⚠️FLUTTER'S OWN CLASS, BY ITS NAMES — no part of its interface. A Flutter
/// that names them otherwise is not held, so a test reads them in the source
/// of the one we build with (a_mac_overwrites_no_letters_still_unread_test),
/// and is red as well the day Flutter bounds them itself.
enum FramesOnTheGPU {
  /// How many frames may be on their way at once. The one written next goes
  /// into the buffer of the fourth back.
  private static let atMost = 3

  /// How long a frame waits for one before it: a GPU that answers no more
  /// leaves the app slow, not stopped. 🔬As it opened on the virtual macOS 15
  /// one frame in each of 6 runs took 1.1 to 1.5 s (검증/맥 2026-12-29), and a
  /// wait of one second let the next write over it.
  private static let patience = DispatchTimeInterval.seconds(5)

  /// What says that each of the latest frames on Flutter's queue is through,
  /// oldest first. One list for every view: they draw from the same four
  /// buffers, on the one raster thread.
  private static var marks: [DispatchSemaphore] = []

  private typealias Notify = @convention(block) () -> Void
  private typealias Present = @convention(c) (
    AnyObject, Selector, NSArray, CFTimeInterval, Notify?
  ) -> Void

  /// Holds them from the next frame on — before Flutter's first view is made.
  /// Whether it can.
  static func hold() -> Bool {
    let present = NSSelectorFromString("presentSurfaces:atTime:notify:")
    guard let manager = NSClassFromString("FlutterSurfaceManager"),
      let method = class_getInstanceMethod(manager, present),
      let queue = class_getInstanceVariable(manager, "_commandQueue")
    else {
      return false
    }
    let presents = unsafeBitCast(method_getImplementation(method), to: Present.self)
    let held: @convention(block) (AnyObject, NSArray, CFTimeInterval, Notify?) -> Void = {
      manager, surfaces, time, notify in
      presents(manager, present, surfaces, time, notify)
      autoreleasepool {
        if let queue = object_getIvar(manager, queue) as? MTLCommandQueue {
          marked(on: queue)
        }
      }
    }
    method_setImplementation(method, imp_implementationWithBlock(held))
    return true
  }

  /// A frame is handed over on [queue], all of it: the next is written once
  /// no more than [atMost] are on their way.
  private static func marked(on queue: MTLCommandQueue) {
    guard let mark = queue.makeCommandBuffer() else {
      return
    }
    let through = DispatchSemaphore(value: 0)
    mark.addCompletedHandler { _ in through.signal() }
    mark.commit()
    marks.append(through)
    if marks.count > atMost {
      _ = marks.removeFirst().wait(timeout: .now() + patience)
    }
  }
}

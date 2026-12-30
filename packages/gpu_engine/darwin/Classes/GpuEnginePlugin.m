#import "GpuEnginePlugin.h"

#import <CoreVideo/CoreVideo.h>
#import <IOSurface/IOSurfaceRef.h>
#import <QuartzCore/QuartzCore.h>
#import <os/lock.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#else
#import <Cocoa/Cocoa.h>
#endif

#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>

// Looked up by Dart through DynamicLibrary.process() (lib/src/
// texture_shim.dart): nothing in the app calls them, so they are kept from
// dead-code stripping and from hidden visibility.
#define GPU_ENGINE_EXPORT __attribute__((visibility("default"), used))

// One registered texture: the CVPixelBuffers of two engine surfaces, of
// which Flutter shows the one |shown| names. The slots never change after
// registration, so the raster thread reading them races with nothing;
// only |shown| moves, atomically — as the Windows shim's slots do
// (windows/gpu_engine_plugin_c_api.cpp).
//
// Each slot holds its own reference, and a CVPixelBuffer holds its
// IOSurface: the pixels outlive the engine's surface for as long as
// Flutter keeps this texture, which it does past unregistration until its
// raster thread lets go (FlutterDarwinExternalTextureMetal holds it).
@interface GpuEngineSharedTexture : NSObject <FlutterTexture>
@property(atomic) int32_t shown;
- (instancetype)initWithFront:(CVPixelBufferRef)front
                         back:(CVPixelBufferRef)back;
@end

@implementation GpuEngineSharedTexture {
  CVPixelBufferRef _slots[2];
}

- (instancetype)initWithFront:(CVPixelBufferRef)front
                         back:(CVPixelBufferRef)back {
  if ((self = [super init])) {
    _slots[0] = CVPixelBufferRetain(front);
    _slots[1] = CVPixelBufferRetain(back);
  }
  return self;
}

- (void)dealloc {
  CVPixelBufferRelease(_slots[0]);
  CVPixelBufferRelease(_slots[1]);
}

// Flutter releases what this returns (FlutterTexture.h, "Copy"), so each
// call hands over a reference of its own.
- (CVPixelBufferRef _Nullable)copyPixelBuffer {
  return CVPixelBufferRetain(_slots[self.shown]);
}

@end

// Every call below comes on the platform thread, where textures must be
// registered (FlutterTexture.h): Dart runs there, the platform and UI
// threads being one on iOS always and on macOS by default
// (FlutterDartProject.mm, FlutterEngine.mm — FLTEnableMergedPlatformUIThread).
static id<FlutterTextureRegistry> gTextures;
static NSMutableDictionary<NSNumber*, GpuEngineSharedTexture*>* gRegistered;
// Who says which view Flutter draws on, once there is one.
static NSObject<FlutterPluginRegistrar>* gRegistrar;

@implementation GpuEnginePlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
  gTextures = [registrar textures];
  gRegistered = [NSMutableDictionary dictionary];
  gRegistrar = registrar;
  // Published, so that the engine lets go of it by name
  // (detachFromEngineForRegistrar:).
  [registrar publish:[[GpuEnginePlugin alloc] init]];
}

// The app goes — passed to the engine's one door (rust/src/told.rs), which
// tells its isolate nothing after: a listener called once its isolate has
// gone ends the process. iOS lets go of its plugins first as its engine
// goes (FlutterEngine.mm, dealloc), before its isolate. ⚠️macOS shuts its
// engine down as the app terminates with no plugin told
// (applicationWillTerminate:): the app's exit tells the door there
// (lib/src/ui/home_page.dart, _handleExitRequested). The engine's library
// is looked up in the process, never loaded.
- (void)detachFromEngineForRegistrar:
    (NSObject<FlutterPluginRegistrar>*)registrar {
  void (*goes)(void) =
      (void (*)(void))dlsym(RTLD_DEFAULT, "gpu_engine_the_app_goes");
  if (goes != NULL) {
    goes();
  }
}

@end

// Registers a texture Flutter reads from CVPixelBuffer |front|, or from
// |back| once gpu_engine_texture_show picks slot 1 (|back| may be null) —
// the buffers gpu_engine_surface_handle gives. A buffer carries its own
// size and layout, so |width|, |height| and |bgra| — the Windows shim's —
// are not read. Returns the texture id, or -1.
GPU_ENGINE_EXPORT int64_t gpu_engine_texture_register(void* front,
                                                      void* back,
                                                      uint32_t width,
                                                      uint32_t height,
                                                      bool bgra) {
  if (gTextures == nil || front == NULL) {
    return -1;
  }
  GpuEngineSharedTexture* texture = [[GpuEngineSharedTexture alloc]
      initWithFront:(CVPixelBufferRef)front
               back:(CVPixelBufferRef)(back != NULL ? back : front)];
  const int64_t texture_id = [gTextures registerTexture:texture];
#if TARGET_OS_OSX
  // 0 is the macOS registry's failure (FlutterTextureRegistrar.mm), whose
  // ids are the textures' addresses. iOS counts its ids from 0 and never
  // fails (ios/.../FlutterEngine.mm, nextTextureId), whatever
  // FlutterTexture.h says.
  if (texture_id == 0) {
    return -1;
  }
#endif
  gRegistered[@(texture_id)] = texture;
  return texture_id;
}

// Shows slot 0 (front) or 1 (back) on the next frame.
GPU_ENGINE_EXPORT bool gpu_engine_texture_show(int64_t texture_id,
                                               int32_t slot) {
  GpuEngineSharedTexture* texture = gRegistered[@(texture_id)];
  if (texture == nil) {
    return false;
  }
  texture.shown = slot == 1 ? 1 : 0;
  [gTextures textureFrameAvailable:texture_id];
  return true;
}

GPU_ENGINE_EXPORT void gpu_engine_texture_unregister(int64_t texture_id) {
  if (gRegistered[@(texture_id)] == nil) {
    return;
  }
  [gTextures unregisterTexture:texture_id];
  [gRegistered removeObjectForKey:@(texture_id)];
}

#if TARGET_OS_IOS
typedef UIView GpuEngineView;
#else
typedef NSView GpuEngineView;
#endif

// A place beneath all Flutter draws of the app: a view beneath Flutter's,
// and on it the layer an engine's picture is shown on while a stroke is
// drawn — seen where Flutter draws nothing, and in no frame of Flutter's
// (rust/native/display/src/apple.rs, which looks these up by name).
@interface GpuEngineBeneath : GpuEngineView
// A layer of its own, not the view's: a view's layer is the view system's to
// change, on its thread, and this one is shown on from the engine's.
@property(nonatomic, readonly) CALayer* picture;
// As |picture|, over it: a small picture that moves by itself, a pen's cursor.
@property(nonatomic, readonly) CALayer* small;
// How many of the window's pixels a point is, a side: read on the engine's
// thread.
@property(atomic) CGFloat scale;
@end

@implementation GpuEngineBeneath

- (instancetype)initBeneath:(GpuEngineView*)flutter scale:(CGFloat)scale {
  if ((self = [super initWithFrame:flutter.frame])) {
    _scale = scale;
    _picture = [CALayer layer];
    _picture.opaque = YES;
    _small = [CALayer layer];
    _small.anchorPoint = CGPointZero;
    _small.hidden = YES;
#if TARGET_OS_IOS
    self.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.userInteractionEnabled = NO;
    [flutter.superview insertSubview:self belowSubview:flutter];
#else
    self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.wantsLayer = YES;
    [flutter.superview addSubview:self
                       positioned:NSWindowBelow
                       relativeTo:flutter];
#endif
    [self.layer addSublayer:_picture];
    [self.layer addSublayer:_small];
  }
  return self;
}

#if TARGET_OS_OSX

// As Flutter's own view is (FlutterView.mm): its layers' places are told
// from the top.
- (BOOL)isFlipped {
  return YES;
}

// No press is its own.
- (NSView*)hitTest:(NSPoint)point {
  return nil;
}

// The window went to a display of another scale.
- (void)viewDidChangeBackingProperties {
  [super viewDidChangeBackingProperties];
  if (self.window != nil) {
    self.scale = self.window.backingScaleFactor;
  }
}

#endif  // TARGET_OS_OSX

@end

// The view Flutter draws on, seen through where it draws nothing from now
// on; nil where the app shows none.
static GpuEngineView* FlutterSeenThrough(void) {
  id shows = gRegistrar.viewController;
  if (![shows isKindOfClass:[FlutterViewController class]]) {
    return nil;
  }
  FlutterViewController* flutter = shows;
#if TARGET_OS_IOS
  GpuEngineView* view = flutter.viewIfLoaded;
  if (view.superview == nil) {
    return nil;
  }
  flutter.viewOpaque = NO;
#else
  // The controller's view is a wrapper, and one of those in it is what
  // Flutter draws on (FlutterViewController.mm, FlutterViewWrapper): the
  // text input's is another, and this file's own.
  GpuEngineView* view = nil;
  for (NSView* in in flutter.viewLoaded ? flutter.view.subviews : @[]) {
    if ([in isKindOfClass:NSClassFromString(@"FlutterView")]) {
      view = in;
    }
  }
  if (view.window == nil) {
    return nil;
  }
  flutter.backgroundColor = NSColor.clearColor;
#endif
  return view;
}

// One, or NULL where the app shows no view of Flutter's — or off the main
// thread. Let go of with gpu_engine_beneath_free.
GPU_ENGINE_EXPORT void* gpu_engine_beneath_new(void) {
  if (!NSThread.isMainThread) {
    return NULL;
  }
  GpuEngineView* flutter = FlutterSeenThrough();
  if (flutter == nil) {
    return NULL;
  }
#if TARGET_OS_IOS
  const CGFloat scale = flutter.traitCollection.displayScale;
#else
  const CGFloat scale = flutter.window.backingScaleFactor;
#endif
  return (void*)CFBridgingRetain([[GpuEngineBeneath alloc] initBeneath:flutter
                                                                scale:scale]);
}

// The CVPixelBuffer |pixels| shown on |beneath| from the display's next
// frame on, its corner at (|x|, |y|) of the window's pixels. On any thread.
GPU_ENGINE_EXPORT void gpu_engine_beneath_show(void* beneath,
                                               void* pixels,
                                               int32_t x,
                                               int32_t y) {
  GpuEngineBeneath* on = (__bridge GpuEngineBeneath*)beneath;
  IOSurfaceRef surface = CVPixelBufferGetIOSurface((CVPixelBufferRef)pixels);
  if (surface == NULL) {
    return;
  }
  // The numbers Flutter's own layer is shown by (iOS' FlutterView.mm, macOS'
  // FlutterSurface.mm): said on the surface, for untold they are the
  // display's own.
  CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CFPropertyListRef named = CGColorSpaceCopyPropertyList(srgb);
  IOSurfaceSetValue(surface, kIOSurfaceColorSpace, named);
  CFRelease(named);
  CGColorSpaceRelease(srgb);
  const CGFloat scale = on.scale;
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  on.picture.contents = (__bridge id)surface;
  on.picture.frame =
      CGRectMake(x / scale, y / scale, IOSurfaceGetWidth(surface) / scale,
                 IOSurfaceGetHeight(surface) / scale);
  // Outermost on this thread, so it is sent now: no run loop would.
  [CATransaction commit];
}

// |texels|, |width| by |height| of them, copied: red, green and blue times
// their alpha, and that — what the small picture over |beneath|'s shows from
// here on, wherever it stands. On any thread.
GPU_ENGINE_EXPORT bool gpu_engine_beneath_over_lays(void* beneath,
                                                    const uint8_t* texels,
                                                    uint32_t width,
                                                    uint32_t height) {
  GpuEngineBeneath* on = (__bridge GpuEngineBeneath*)beneath;
  const size_t across = (size_t)width * 4;
  CFDataRef copied = CFDataCreate(NULL, texels, (CFIndex)(across * height));
  CGDataProviderRef from = CGDataProviderCreateWithCFData(copied);
  CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGImageRef image = CGImageCreate(
      width, height, 8, 32, across, srgb,
      (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big,
      from, NULL, false, kCGRenderingIntentDefault);
  CGColorSpaceRelease(srgb);
  CGDataProviderRelease(from);
  CFRelease(copied);
  if (image == NULL) {
    return false;
  }
  const CGFloat scale = on.scale;
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  on.small.contents = (__bridge id)image;
  on.small.bounds = CGRectMake(0, 0, width / scale, height / scale);
  [CATransaction commit];
  CGImageRelease(image);
  return true;
}

// The small picture over |beneath|'s with its corner at (|x|, |y|) of the
// window's pixels from the display's next frame on — or, not |seen|, gone.
// On any thread.
GPU_ENGINE_EXPORT void gpu_engine_beneath_over_stands(void* beneath,
                                                      bool seen,
                                                      int32_t x,
                                                      int32_t y) {
  GpuEngineBeneath* on = (__bridge GpuEngineBeneath*)beneath;
  const CGFloat scale = on.scale;
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  on.small.hidden = !seen;
  if (seen) {
    on.small.position = CGPointMake(x / scale, y / scale);
  }
  [CATransaction commit];
}

// Whether the display reads |pixels| still: whether anyone but this process
// has their surface in use.
//
// 🚨A CVPIXELBUFFER IS A USE OF ITS SURFACE FOR AS LONG AS IT LIVES, and the
// engine keeps one of each: asked of the surface as it is, the answer was
// always yes. No surface ever came free, and a canvas newly there drew its
// first 0.4 s of a stroke in the app's frames, for want of one — till the
// app no longer waited for the word (`ScreenTurns.readBoundMicros`), and
// from there on drew on what the display might read. 🔬검증/맥 2026-12-29
// (card letters-break-in-a-virtual-old-mac): of 13,000 put up on an iPad
// one came free; with this process's own uses taken off, on a Mac, 590 of
// 590, 8.4 ms behind on the average.
//
// This process's uses are counted apart (IOSurfaceGetUseCount) but asked
// after with everyone's (IOSurfaceIsInUse): so they are laid down for the
// asking and taken up again. The pixel buffer holds the surface meanwhile.
GPU_ENGINE_EXPORT bool gpu_engine_beneath_is_read(void* pixels) {
  static os_unfair_lock one_at_a_time = OS_UNFAIR_LOCK_INIT;
  IOSurfaceRef surface = CVPixelBufferGetIOSurface((CVPixelBufferRef)pixels);
  if (surface == NULL) {
    return false;
  }
  os_unfair_lock_lock(&one_at_a_time);
  int32_t own = 0;
  while (IOSurfaceGetUseCount(surface) > 0) {
    IOSurfaceDecrementUseCount(surface);
    own += 1;
  }
  const bool read = IOSurfaceIsInUse(surface);
  for (; own > 0; own -= 1) {
    IOSurfaceIncrementUseCount(surface);
  }
  os_unfair_lock_unlock(&one_at_a_time);
  return read;
}

// ⚠️Let go of on the main thread too: a view is, by whoever holds it last.
GPU_ENGINE_EXPORT void gpu_engine_beneath_free(void* beneath) {
  dispatch_async(dispatch_get_main_queue(), ^{
    GpuEngineBeneath* gone = CFBridgingRelease(beneath);
    [gone removeFromSuperview];
  });
}

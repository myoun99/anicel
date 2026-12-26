#import "GpuEnginePlugin.h"

#import <CoreVideo/CoreVideo.h>
#if TARGET_OS_IOS
#import <IOSurface/IOSurfaceRef.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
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
#if TARGET_OS_IOS
// Who says which view Flutter draws on, once there is one.
static NSObject<FlutterPluginRegistrar>* gRegistrar;
#endif

@implementation GpuEnginePlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
  gTextures = [registrar textures];
  gRegistered = [NSMutableDictionary dictionary];
#if TARGET_OS_IOS
  gRegistrar = registrar;
#endif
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

// A place beneath all Flutter draws of the app: a view beneath Flutter's,
// and on it the layer an engine's picture is shown on while a stroke is
// drawn — seen where Flutter draws nothing, and in no frame of Flutter's
// (rust/native/display/src/ios.rs, which looks these up by name).
@interface GpuEngineBeneath : NSObject
@property(nonatomic, readonly) UIView* view;
// A layer of its own, not the view's: a view's layer is UIKit's to change,
// on its thread, and this one is shown on from the engine's.
@property(nonatomic, readonly) CALayer* picture;
@property(nonatomic, readonly) CGFloat scale;
@end

@implementation GpuEngineBeneath

- (instancetype)initBeneath:(UIView*)flutter in:(UIView*)around {
  if ((self = [super init])) {
    _scale = flutter.traitCollection.displayScale;
    _view = [[UIView alloc] initWithFrame:flutter.frame];
    _view.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _view.userInteractionEnabled = NO;
    _picture = [CALayer layer];
    _picture.opaque = YES;
    [_view.layer addSublayer:_picture];
    [around insertSubview:_view belowSubview:flutter];
  }
  return self;
}

@end

// One, or NULL where the app shows no view of Flutter's — or off UIKit's
// thread. Let go of with gpu_engine_beneath_free.
GPU_ENGINE_EXPORT void* gpu_engine_beneath_new(void) {
  if (!NSThread.isMainThread) {
    return NULL;
  }
  UIViewController* shows = gRegistrar.viewController;
  if (![shows isKindOfClass:[FlutterViewController class]]) {
    return NULL;
  }
  UIView* flutter = shows.viewIfLoaded;
  if (flutter.superview == nil) {
    return NULL;
  }
  // What it draws covers it but where a hole is laid.
  ((FlutterViewController*)shows).viewOpaque = NO;
  return (void*)CFBridgingRetain([[GpuEngineBeneath alloc]
      initBeneath:flutter
               in:flutter.superview]);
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
  // The numbers Flutter's own layer is shown by (FlutterView.mm): said on
  // the surface, for untold they are the display's own.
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

// Whether the display reads |pixels| still.
GPU_ENGINE_EXPORT bool gpu_engine_beneath_is_read(void* pixels) {
  IOSurfaceRef surface = CVPixelBufferGetIOSurface((CVPixelBufferRef)pixels);
  return surface != NULL && IOSurfaceIsInUse(surface);
}

GPU_ENGINE_EXPORT void gpu_engine_beneath_free(void* beneath) {
  GpuEngineBeneath* gone = CFBridgingRelease(beneath);
  dispatch_async(dispatch_get_main_queue(), ^{
    [gone.view removeFromSuperview];
  });
}

#endif  // TARGET_OS_IOS

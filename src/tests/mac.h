// The few Mac declarations this test needs, written by hand (there is no Mac SDK on the machine that builds it).
#include <stdint.h>
#include <stddef.h>
typedef unsigned long NSUInteger; typedef long NSInteger; typedef signed char BOOL; typedef double CGFloat; typedef double CFTimeInterval;
#define YES ((BOOL)1)
#define NO ((BOOL)0)
#define nil ((id)0)
typedef struct objc_object *id_; typedef struct objc_selector *SEL_;
typedef struct { NSUInteger location, length; } NSRange; typedef struct { CGFloat x, y; } CGPoint; typedef struct { CGFloat w, h; } CGSize; typedef struct { CGPoint o; CGSize s; } CGRect;
typedef struct { NSUInteger w, h, d; } MTLSize; typedef struct { NSUInteger x, y, z; } MTLOrigin; typedef struct { MTLOrigin o; MTLSize s; } MTLRegion;
typedef struct { double r, g, b, a; } MTLClearColor; typedef struct { double x, y, w, h, n, f; } MTLViewport; typedef struct { NSUInteger x, y, w, h; } MTLScissorRect;
@class NSString, NSError, NSArray, NSDate, NSEvent;
__attribute__((objc_root_class)) @interface NSObject + (id)new; + (id)alloc; - (id)init; - (id)retain; - (void)release; - (id)autorelease; - (BOOL)respondsToSelector:(SEL)s; @end
@interface NSString : NSObject + (NSString *)stringWithUTF8String:(const char *)s; - (const char *)UTF8String; @end
@interface NSConstantString : NSString { char *c; unsigned n; } @end
@interface NSError : NSObject - (NSString *)localizedDescription; @end
@interface NSArray : NSObject - (NSUInteger)count; - (id)objectAtIndex:(NSUInteger)i; @end
@protocol MTLResource - (void)setLabel:(NSString *)l; @end
@protocol MTLBuffer <MTLResource> - (void *)contents; - (NSUInteger)length; - (void)didModifyRange:(NSRange)r; @end
@protocol MTLTexture <MTLResource> - (void)replaceRegion:(MTLRegion)r mipmapLevel:(NSUInteger)l withBytes:(const void *)b bytesPerRow:(NSUInteger)n; - (void)replaceRegion:(MTLRegion)r mipmapLevel:(NSUInteger)l slice:(NSUInteger)s withBytes:(const void *)b bytesPerRow:(NSUInteger)n bytesPerImage:(NSUInteger)i; - (NSUInteger)width; - (NSUInteger)height; @end
@protocol MTLFunction - (id)newArgumentEncoderWithBufferIndex:(NSUInteger)i; @end
@protocol MTLSamplerState @end @protocol MTLDepthStencilState @end @protocol MTLEvent @end
@protocol MTLRenderPipelineState @end
@protocol MTLComputePipelineState - (NSUInteger)maxTotalThreadsPerThreadgroup; @end
@protocol MTLDrawable - (void)present; - (CFTimeInterval)presentedTime; - (void)addPresentedHandler:(void (^)(id))b; @end
@protocol CAMetalDrawable <MTLDrawable> - (id<MTLTexture>)texture; @end
@interface MTLTextureDescriptor : NSObject + (MTLTextureDescriptor *)texture2DDescriptorWithPixelFormat:(NSUInteger)f width:(NSUInteger)w height:(NSUInteger)h mipmapped:(BOOL)m;
- (void)setTextureType:(NSUInteger)v; - (void)setUsage:(NSUInteger)v; - (void)setStorageMode:(NSUInteger)v; - (void)setArrayLength:(NSUInteger)v; - (void)setDepth:(NSUInteger)v; - (void)setSampleCount:(NSUInteger)v; - (void)setMipmapLevelCount:(NSUInteger)v; @end
@interface MTLSamplerDescriptor : NSObject - (void)setMinFilter:(NSUInteger)v; - (void)setMagFilter:(NSUInteger)v; - (void)setMipFilter:(NSUInteger)v; - (void)setSAddressMode:(NSUInteger)v; - (void)setTAddressMode:(NSUInteger)v; - (void)setCompareFunction:(NSUInteger)v; - (void)setSupportArgumentBuffers:(BOOL)v; - (void)setMaxAnisotropy:(NSUInteger)v; @end
@interface MTLDepthStencilDescriptor : NSObject - (void)setDepthCompareFunction:(NSUInteger)v; - (void)setDepthWriteEnabled:(BOOL)v; @end
@interface MTLFunctionConstantValues : NSObject - (void)setConstantValue:(const void *)v type:(NSUInteger)t atIndex:(NSUInteger)i; @end
@interface MTLVertexAttribute : NSObject - (void)setFormat:(NSUInteger)v; - (void)setOffset:(NSUInteger)v; - (void)setBufferIndex:(NSUInteger)v; @end
@interface MTLVertexLayout : NSObject - (void)setStride:(NSUInteger)v; - (void)setStepFunction:(NSUInteger)v; - (void)setStepRate:(NSUInteger)v; @end
@interface MTLSlots : NSObject - (id)objectAtIndexedSubscript:(NSUInteger)i; @end
@interface MTLVertexDescriptor : NSObject + (MTLVertexDescriptor *)vertexDescriptor; - (MTLSlots *)attributes; - (MTLSlots *)layouts; @end
@interface MTLColorSlot : NSObject - (void)setPixelFormat:(NSUInteger)v; - (void)setBlendingEnabled:(BOOL)v; - (void)setSourceRGBBlendFactor:(NSUInteger)v; - (void)setDestinationRGBBlendFactor:(NSUInteger)v; - (void)setSourceAlphaBlendFactor:(NSUInteger)v; - (void)setDestinationAlphaBlendFactor:(NSUInteger)v; - (void)setWriteMask:(NSUInteger)v; @end
@interface MTLRenderPipelineDescriptor : NSObject - (void)setVertexFunction:(id)f; - (void)setFragmentFunction:(id)f; - (void)setVertexDescriptor:(id)d; - (MTLSlots *)colorAttachments; - (void)setDepthAttachmentPixelFormat:(NSUInteger)v; - (void)setRasterSampleCount:(NSUInteger)v; - (void)setInputPrimitiveTopology:(NSUInteger)v; - (void)setSupportIndirectCommandBuffers:(BOOL)v; - (void)setTessellationPartitionMode:(NSUInteger)v; - (void)setMaxTessellationFactor:(NSUInteger)v; - (void)setTessellationOutputWindingOrder:(NSUInteger)v; @end
@interface MTLPassSlot : NSObject - (void)setTexture:(id)t; - (void)setResolveTexture:(id)t; - (void)setLevel:(NSUInteger)v; - (void)setSlice:(NSUInteger)v; - (void)setLoadAction:(NSUInteger)v; - (void)setStoreAction:(NSUInteger)v; - (void)setClearColor:(MTLClearColor)c; - (void)setClearDepth:(double)d; @end
@interface MTLRenderPassDescriptor : NSObject + (MTLRenderPassDescriptor *)renderPassDescriptor; - (MTLSlots *)colorAttachments; - (MTLPassSlot *)depthAttachment; - (void)setVisibilityResultBuffer:(id)b; - (void)setRenderTargetArrayLength:(NSUInteger)v; @end
@interface MTLIndirectCommandBufferDescriptor : NSObject - (void)setCommandTypes:(NSUInteger)v; - (void)setInheritPipelineState:(BOOL)v; - (void)setInheritBuffers:(BOOL)v; - (void)setMaxVertexBufferBindCount:(NSUInteger)v; - (void)setMaxFragmentBufferBindCount:(NSUInteger)v; @end
@protocol MTLIndirectRenderCommand - (void)setRenderPipelineState:(id)p; - (void)setVertexBuffer:(id)b offset:(NSUInteger)o atIndex:(NSUInteger)i; - (void)drawPrimitives:(NSUInteger)t vertexStart:(NSUInteger)s vertexCount:(NSUInteger)n instanceCount:(NSUInteger)k baseInstance:(NSUInteger)b; @end
@protocol MTLIndirectCommandBuffer <MTLResource> - (id<MTLIndirectRenderCommand>)indirectRenderCommandAtIndex:(NSUInteger)i; @end
@protocol MTLArgumentEncoder - (NSUInteger)encodedLength; - (void)setArgumentBuffer:(id)b offset:(NSUInteger)o; - (void)setTexture:(id)t atIndex:(NSUInteger)i; - (void)setSamplerState:(id)s atIndex:(NSUInteger)i; - (void)setBuffer:(id)b offset:(NSUInteger)o atIndex:(NSUInteger)i; @end
@protocol MTLRenderCommandEncoder - (void)setRenderPipelineState:(id)p; - (void)setVertexBuffer:(id)b offset:(NSUInteger)o atIndex:(NSUInteger)i; - (void)setVertexBufferOffset:(NSUInteger)o atIndex:(NSUInteger)i; - (void)setVertexBytes:(const void *)p length:(NSUInteger)n atIndex:(NSUInteger)i;
- (void)setFragmentBuffer:(id)b offset:(NSUInteger)o atIndex:(NSUInteger)i; - (void)setFragmentBufferOffset:(NSUInteger)o atIndex:(NSUInteger)i; - (void)setFragmentBytes:(const void *)p length:(NSUInteger)n atIndex:(NSUInteger)i; - (void)setFragmentTexture:(id)t atIndex:(NSUInteger)i; - (void)setFragmentSamplerState:(id)s atIndex:(NSUInteger)i;
- (void)setDepthStencilState:(id)s; - (void)setCullMode:(NSUInteger)v; - (void)setFrontFacingWinding:(NSUInteger)v; - (void)setDepthBias:(float)b slopeScale:(float)s clamp:(float)c; - (void)setViewport:(MTLViewport)v; - (void)setVisibilityResultMode:(NSUInteger)m offset:(NSUInteger)o;
- (void)drawPrimitives:(NSUInteger)t vertexStart:(NSUInteger)s vertexCount:(NSUInteger)n; - (void)drawPrimitives:(NSUInteger)t vertexStart:(NSUInteger)s vertexCount:(NSUInteger)n instanceCount:(NSUInteger)k; - (void)drawIndexedPrimitives:(NSUInteger)t indexCount:(NSUInteger)n indexType:(NSUInteger)y indexBuffer:(id)b indexBufferOffset:(NSUInteger)o;
- (void)setTessellationFactorBuffer:(id)b offset:(NSUInteger)o instanceStride:(NSUInteger)s; - (void)drawPatches:(NSUInteger)c patchStart:(NSUInteger)s patchCount:(NSUInteger)n patchIndexBuffer:(id)b patchIndexBufferOffset:(NSUInteger)o instanceCount:(NSUInteger)k baseInstance:(NSUInteger)bi;
- (void)executeCommandsInBuffer:(id)b withRange:(NSRange)r; - (void)useResource:(id)r usage:(NSUInteger)u; - (void)endEncoding; @end
@protocol MTLComputeCommandEncoder - (void)setComputePipelineState:(id)p; - (void)setBuffer:(id)b offset:(NSUInteger)o atIndex:(NSUInteger)i; - (void)setBytes:(const void *)p length:(NSUInteger)n atIndex:(NSUInteger)i; - (void)setTexture:(id)t atIndex:(NSUInteger)i; - (void)useResource:(id)r usage:(NSUInteger)u; - (void)setThreadgroupMemoryLength:(NSUInteger)n atIndex:(NSUInteger)i;
- (void)dispatchThreadgroups:(MTLSize)n threadsPerThreadgroup:(MTLSize)t; - (void)endEncoding; @end
@protocol MTLBlitCommandEncoder - (void)generateMipmapsForTexture:(id)t; - (void)copyFromTexture:(id)a sourceSlice:(NSUInteger)as sourceLevel:(NSUInteger)al sourceOrigin:(MTLOrigin)ao sourceSize:(MTLSize)sz toTexture:(id)b destinationSlice:(NSUInteger)bs destinationLevel:(NSUInteger)bl destinationOrigin:(MTLOrigin)bo;
- (void)copyFromBuffer:(id)b sourceOffset:(NSUInteger)o sourceBytesPerRow:(NSUInteger)r sourceBytesPerImage:(NSUInteger)i sourceSize:(MTLSize)s toTexture:(id)t destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl destinationOrigin:(MTLOrigin)dst;
- (void)copyFromTexture:(id)t sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl sourceOrigin:(MTLOrigin)so sourceSize:(MTLSize)sz toBuffer:(id)b destinationOffset:(NSUInteger)o destinationBytesPerRow:(NSUInteger)r destinationBytesPerImage:(NSUInteger)i;
- (void)copyFromBuffer:(id)a sourceOffset:(NSUInteger)ao toBuffer:(id)b destinationOffset:(NSUInteger)bo size:(NSUInteger)n; - (void)endEncoding; @end
@protocol MTLCommandBuffer - (id<MTLRenderCommandEncoder>)renderCommandEncoderWithDescriptor:(id)d; - (id<MTLComputeCommandEncoder>)computeCommandEncoder; - (id<MTLBlitCommandEncoder>)blitCommandEncoder; - (void)presentDrawable:(id)d; - (void)addCompletedHandler:(void (^)(id<MTLCommandBuffer>))b; - (void)addScheduledHandler:(void (^)(id<MTLCommandBuffer>))b;
- (void)commit; - (void)waitUntilCompleted; - (NSUInteger)status; - (NSError *)error; - (CFTimeInterval)GPUStartTime; - (CFTimeInterval)GPUEndTime; - (void)encodeSignalEvent:(id)e value:(uint64_t)v; - (void)encodeWaitForEvent:(id)e value:(uint64_t)v; @end
@protocol MTLCommandQueue - (id<MTLCommandBuffer>)commandBuffer; @end
@protocol MTLLibrary - (id<MTLFunction>)newFunctionWithName:(NSString *)n; - (id<MTLFunction>)newFunctionWithName:(NSString *)n constantValues:(id)v error:(NSError **)e; - (NSArray *)functionNames; - (void)newFunctionWithName:(NSString *)n constantValues:(id)v completionHandler:(void (^)(id, NSError *))h; @end
@protocol MTLDevice - (void)newLibraryWithSource:(NSString *)s options:(id)o completionHandler:(void (^)(id, NSError *))h; - (NSString *)name; - (id<MTLCommandQueue>)newCommandQueue; - (id<MTLBuffer>)newBufferWithLength:(NSUInteger)n options:(NSUInteger)o; - (id<MTLTexture>)newTextureWithDescriptor:(id)d; - (id<MTLSamplerState>)newSamplerStateWithDescriptor:(id)d; - (id<MTLDepthStencilState>)newDepthStencilStateWithDescriptor:(id)d;
- (id<MTLLibrary>)newLibraryWithSource:(NSString *)s options:(id)o error:(NSError **)e; - (id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor:(id)d error:(NSError **)e; - (id<MTLComputePipelineState>)newComputePipelineStateWithFunction:(id)f error:(NSError **)e; - (id<MTLEvent>)newEvent;
- (id<MTLIndirectCommandBuffer>)newIndirectCommandBufferWithDescriptor:(id)d maxCommandCount:(NSUInteger)n options:(NSUInteger)o; - (NSUInteger)currentAllocatedSize; @end
id<MTLDevice> MTLCreateSystemDefaultDevice(void);
@interface CALayer : NSObject - (void)setFrame:(CGRect)r; - (void)setOpaque:(BOOL)v; - (void)setContentsScale:(CGFloat)s; @end
@interface CAMetalLayer : CALayer - (void)setDevice:(id)d; - (void)setPixelFormat:(NSUInteger)f; - (void)setFramebufferOnly:(BOOL)v; - (void)setDrawableSize:(CGSize)s; - (void)setDisplaySyncEnabled:(BOOL)v; - (void)setMaximumDrawableCount:(NSUInteger)n; - (id<CAMetalDrawable>)nextDrawable; @end
@interface NSScreen : NSObject + (NSScreen *)mainScreen; - (CGRect)frame; - (CGFloat)backingScaleFactor; - (NSInteger)maximumFramesPerSecond; @end
@interface NSView : NSObject - (void)setLayer:(CALayer *)l; - (void)setWantsLayer:(BOOL)v; @end
@interface NSWindow : NSObject - (id)initWithContentRect:(CGRect)r styleMask:(NSUInteger)m backing:(NSUInteger)b defer:(BOOL)d; - (void)setLevel:(NSInteger)l; - (NSView *)contentView; - (void)makeKeyAndOrderFront:(id)s; - (void)setOpaque:(BOOL)v; - (void)orderOut:(id)s; @end
@interface NSCursor : NSObject + (void)hide; + (void)unhide; @end
@interface NSApplication : NSObject + (NSApplication *)sharedApplication; - (BOOL)setActivationPolicy:(NSInteger)p; - (void)finishLaunching; - (void)activateIgnoringOtherApps:(BOOL)v; - (NSEvent *)nextEventMatchingMask:(unsigned long long)m untilDate:(NSDate *)d inMode:(NSString *)o dequeue:(BOOL)q; - (void)sendEvent:(NSEvent *)e; @end
extern NSString *const NSDefaultRunLoopMode;
typedef struct dispatch_semaphore_s *dispatch_semaphore_t; dispatch_semaphore_t dispatch_semaphore_create(long); long dispatch_semaphore_wait(dispatch_semaphore_t, uint64_t); long dispatch_semaphore_signal(dispatch_semaphore_t); uint64_t dispatch_time(uint64_t, int64_t);
typedef struct FILE_ FILE; FILE *fopen(const char *, const char *); int fclose(FILE *); size_t fread(void *, size_t, size_t, FILE *); size_t fwrite(const void *, size_t, size_t, FILE *); int printf(const char *, ...); int fflush(FILE *); int snprintf(char *, size_t, const char *, ...);
void *malloc(size_t); void *calloc(size_t, size_t); void free(void *); void *memset(void *, int, size_t); void *memcpy(void *, const void *, size_t); int memcmp(const void *, const void *, size_t); size_t strlen(const char *); int strcmp(const char *, const char *); int atoi(const char *); void qsort(void *, size_t, size_t, int (*)(const void *, const void *)); void exit(int); void _exit(int); unsigned alarm(unsigned); int usleep(unsigned);
double sin(double); double cos(double); double sqrt(double); double tan(double); int getrusage(int, void *);
#define CLOCK_UPTIME_RAW 8
uint64_t clock_gettime_nsec_np(int);

// Test only: gives a test Mac a display like a 14-inch MacBook Pro's (1512 × 982 points, two pixels each), and makes it the main one, for as long as this runs.
// retina <width> <height> <seconds>
#import <AppKit/AppKit.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property (retain, nonatomic) NSString *name;
@property (nonatomic) unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property (nonatomic) CGSize sizeInMillimeters;
@property (copy, nonatomic) void (^terminationHandler)(id, id);
- (void)setDispatchQueue:(dispatch_queue_t)queue;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property (retain, nonatomic) NSArray *modes;
@property (nonatomic) unsigned int hiDPI;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property (readonly, nonatomic) unsigned int displayID;
@end
int main(int argc, char **argv) { @autoreleasepool {
    unsigned int w = argc > 1 ? atoi(argv[1]) : 1512, h = argc > 2 ? atoi(argv[2]) : 982; double seconds = argc > 3 ? atof(argv[3]) : 600;
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), M = NSClassFromString(@"CGVirtualDisplayMode"), S = NSClassFromString(@"CGVirtualDisplaySettings"), V = NSClassFromString(@"CGVirtualDisplay");
    if (!D || !M || !S || !V) { printf("no such thing here\n"); return 1; }
    CGVirtualDisplayDescriptor *d = [D new];
    [d setDispatchQueue:dispatch_get_main_queue()];
    d.name = @"Retina"; d.maxPixelsWide = w * 2; d.maxPixelsHigh = h * 2; d.sizeInMillimeters = CGSizeMake(302, 196); d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = 1;
    CGVirtualDisplay *v = [[V alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [S new];
    s.hiDPI = 1; s.modes = @[[[M alloc] initWithWidth:w * 2 height:h * 2 refreshRate:60], [[M alloc] initWithWidth:w height:h refreshRate:60]];
    BOOL ok = [v applySettings:s];
    unsigned int mine = v.displayID, old = CGMainDisplayID(); printf("made %d display %u, the main one is %u\n", ok, mine, old); fflush(stdout);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
    NSArray *all = CFBridgingRelease(CGDisplayCopyAllDisplayModes(mine, (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES}));
    CGDisplayModeRef best = NULL;
    for (id one in all) { CGDisplayModeRef m = (__bridge CGDisplayModeRef)one; if (CGDisplayModeGetWidth(m) == w && CGDisplayModeGetPixelWidth(m) == w * 2) best = m; }
    printf("%lu modes, a sharp one: %s\n", (unsigned long)all.count, best ? "yes" : "no");
    CGDisplayConfigRef c; CGBeginDisplayConfiguration(&c);
    if (best) CGConfigureDisplayWithDisplayMode(c, mine, best, NULL);
    CGConfigureDisplayOrigin(c, mine, 0, 0); CGConfigureDisplayOrigin(c, old, w, 0);
    printf("arranged %d\n", CGCompleteDisplayConfiguration(c, kCGConfigureForSession));
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
    CGRect b = CGDisplayBounds(mine); printf("main %d, %.0f x %.0f points, %zu pixels wide\n", CGMainDisplayID() == mine, b.size.width, b.size.height, CGDisplayModeGetPixelWidth(CGDisplayCopyDisplayMode(mine))); fflush(stdout);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
    (void)v;
} return 0; }

// Test only: a small app with a window and a menu, to be installed, updated, quit and uninstalled. "Stubborn" in its
// Info.plist: it says no when it's asked to quit.
#import <AppKit/AppKit.h>
@interface D : NSObject <NSApplicationDelegate>
@end
@implementation D { NSWindow *w; }
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    NSDictionary *i = NSBundle.mainBundle.infoDictionary;
    w = [[NSWindow alloc] initWithContentRect:NSMakeRect(240, 200, 460, 240) styleMask:15 backing:NSBackingStoreBuffered defer:NO];
    w.title = [NSString stringWithFormat:@"%@ %@", i[@"CFBundleName"], i[@"CFBundleShortVersionString"]];
    NSMenu *bar = [NSMenu new], *own = [NSMenu new]; NSMenuItem *first = [NSMenuItem new]; first.submenu = own; [bar addItem:first];
    [own addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"]; NSApp.mainMenu = bar;
    [w makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)s { return [NSBundle.mainBundle.infoDictionary[@"Stubborn"] boolValue] ? NSTerminateCancel : NSTerminateNow; }
@end
int main(void) { @autoreleasepool { D *d = [D new]; [NSApplication sharedApplication]; NSApp.delegate = d; [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular]; [NSApp run]; } }

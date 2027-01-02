// Keeps the Dock icon matched to the style, and to light and dark, while CourseLoad is closed. The Dock loads this by itself when CourseLoad
// is kept in it. While the app is open it sets its own icon (B/DockIcon.swift): keep the two rules the same.
#import <Cocoa/Cocoa.h>

@interface CourseLoadDockTile : NSObject <NSDockTilePlugIn>
@property (strong) NSDockTile *tile;
@end

@implementation CourseLoadDockTile
static NSString *const kApp = @"app.courseload.mac";

- (void)setDockTile:(NSDockTile *)tile {
    NSDistributedNotificationCenter *c = NSDistributedNotificationCenter.defaultCenter;
    [c removeObserver:self];
    self.tile = tile;
    if (!tile) return;
    for (NSString *n in @[ @"app.courseload.mac.style", @"AppleInterfaceThemeChangedNotification", @"AppleIconAppearanceThemeChangedNotification" ])
        [c addObserver:self selector:@selector(changed:) name:n object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [self draw];
}
- (void)changed:(NSNotification *)n { dispatch_async(dispatch_get_main_queue(), ^{ [self draw]; }); }

static NSString *setting(NSString *key, CFStringRef app) {
    CFPreferencesAppSynchronize(app);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, app));
    return [v isKindOfClass:NSString.class] ? v : @"";
}
- (void)draw {
    NSImage *image = nil;
    if ([setting(@"design", (__bridge CFStringRef)kApp) isEqual:@"b"]) {
        NSString *icons = setting(@"AppleIconAppearanceTheme", kCFPreferencesAnyApplication);
        BOOL night = [setting(@"AppleInterfaceStyle", kCFPreferencesAnyApplication) isEqual:@"Dark"];
        NSString *mode = setting(@"b.mode", (__bridge CFStringRef)kApp); // the app's own choice comes first
        BOOL dark = [mode isEqual:@"dark"] || (![mode isEqual:@"light"] && (night || [icons hasSuffix:@"Dark"]));
        // This sits in CourseLoad.app/Contents/PlugIns, and the pictures in Contents/Resources.
        NSURL *contents = [NSBundle bundleForClass:self.class].bundleURL.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
        image = [[NSImage alloc] initWithContentsOfURL:[contents URLByAppendingPathComponent:dark ? @"Resources/GlassIcon-Dark.png" : @"Resources/GlassIcon.png"]];
    }
    self.tile.contentView = image ? [NSImageView imageViewWithImage:image] : nil;
    [self.tile display];
}
- (void)dealloc { [NSDistributedNotificationCenter.defaultCenter removeObserver:self]; }
@end

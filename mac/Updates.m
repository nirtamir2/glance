#import "MenuPage.h"
#import <Sparkle/Sparkle.h>

// Keep scheduled checks quiet. An available update lights up the menu bar
// control until the user brings Sparkle forward, even in an accessory app.
@interface GlanceUpdates : NSObject <SPUUpdaterDelegate, SPUStandardUserDriverDelegate>
@property SPUStandardUpdaterController *controller;
@property MenuAction *button;
@property(copy) BOOL (^busy)(void), (^hasTranscript)(void);
@end

@implementation GlanceUpdates
- (void)options:(NSButton *)sender {
    SPUUpdater *updater = self.controller.updater;
    NSMenu *menu = NSMenu.new;
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    [menu addItemWithTitle:[@"Glance " stringByAppendingString:version] action:nil keyEquivalent:@""];
    NSMenuItem *check = [menu addItemWithTitle:@"Check for Updates…" action:@selector(checkForUpdates:) keyEquivalent:@""];
    check.target = self.controller;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *automatic = [menu addItemWithTitle:@"Check Automatically" action:@selector(checks:) keyEquivalent:@""];
    automatic.target = self;
    automatic.state = updater.automaticallyChecksForUpdates;
    if (updater.allowsAutomaticUpdates) {
        NSMenuItem *install = [menu addItemWithTitle:@"Install Updates on Quit" action:@selector(install:) keyEquivalent:@""];
        install.target = self;
        install.state = updater.automaticallyDownloadsUpdates;
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,NSMinY(sender.bounds)) inView:sender];
}
- (void)checks:(id)sender {
    SPUUpdater *updater = self.controller.updater;
    updater.automaticallyChecksForUpdates = !updater.automaticallyChecksForUpdates;
}
- (void)install:(id)sender {
    SPUUpdater *updater = self.controller.updater;
    updater.automaticallyDownloadsUpdates = !updater.automaticallyDownloadsUpdates;
}
- (BOOL)supportsGentleScheduledUpdateReminders { return YES; }
- (BOOL)standardUserDriverShouldHandleShowingScheduledUpdate:(SUAppcastItem *)item andInImmediateFocus:(BOOL)focus {
    return NO;
}
- (void)standardUserDriverWillHandleShowingUpdate:(BOOL)show forUpdate:(SUAppcastItem *)item state:(SPUUserUpdateState *)state {
    if (!show) [self markAvailable:YES];
}
- (void)standardUserDriverWillFinishUpdateSession { [self markAvailable:NO]; }
- (void)markAvailable:(BOOL)available {
    self.button.symbol = available ? @"arrow.down.circle.fill" : @"arrow.triangle.2.circlepath";
    self.button.toolTip = available ? @"Update available" : @"Software updates";
    [self.button setAccessibilityLabel:self.button.toolTip];
    self.button.needsDisplay = YES;
}
- (BOOL)updaterShouldRelaunchApplication:(SPUUpdater *)updater {
    if (!self.busy() && !self.hasTranscript()) return YES;
    NSAlert *alert = NSAlert.new;
    alert.messageText = @"Finish your session before updating";
    alert.informativeText = @"Stop captions, finish downloads and save any transcript you need. Quit Glance when you’re ready to update.";
    [alert runModal];
    return NO;
}
@end

void prepareUpdates(MenuPage *page, CGFloat headerY, BOOL (^busy)(void), BOOL (^hasTranscript)(void)) {
    // The Blood executable also runs without a bundle for local tests.
    NSBundle *app = NSBundle.mainBundle;
    if (![app objectForInfoDictionaryKey:@"SUFeedURL"]) return;
    NSBundle *framework = [NSBundle bundleWithURL:[app.privateFrameworksURL URLByAppendingPathComponent:@"Sparkle.framework"]];
    Class controller = [framework classNamed:@"SPUStandardUpdaterController"];
    if (!controller) { NSLog(@"Could not load the bundled Sparkle framework"); return; }
    static GlanceUpdates *updates;
    updates = GlanceUpdates.new;
    updates.busy = busy;
    updates.hasTranscript = hasTranscript;
    updates.button = [page button:@"" symbol:@"" frame:NSMakeRect(178,headerY,32,30) action:0];
    updates.button.target = updates;
    updates.button.action = @selector(options:);
    [updates markAvailable:NO];
    updates.controller = [[controller alloc] initWithStartingUpdater:YES updaterDelegate:updates userDriverDelegate:updates];
}

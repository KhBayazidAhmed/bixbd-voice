#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Carbon/Carbon.h>
#import <IOKit/hidsystem/IOLLEvent.h>

static NSAttributedString *voiceCredits(void) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = NSTextAlignmentCenter;
    style.lineSpacing = 4;
    NSMutableAttributedString *credits = [[NSMutableAttributedString alloc]
        initWithString:@"info.bixbd@gmail.com\nbixbd.com   ·   GitHub"
        attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13], NSParagraphStyleAttributeName: style}];
    NSDictionary *links = @{
        @"info.bixbd@gmail.com": @"mailto:info.bixbd@gmail.com",
        @"bixbd.com": @"https://www.bixbd.com/",
        @"GitHub": @"https://github.com/bixbd/bixbd-voice"
    };
    for (NSString *label in links) {
        [credits addAttribute:NSLinkAttributeName value:[NSURL URLWithString:links[label]]
                        range:[credits.string rangeOfString:label]];
    }
    return credits;
}

void voice_status_about(void) {
    @autoreleasepool {
        [NSApp activateIgnoringOtherApps:YES];
        [NSApp orderFrontStandardAboutPanelWithOptions:@{
            NSAboutPanelOptionApplicationName: @"BixBD Voice",
            NSAboutPanelOptionCredits: voiceCredits()
        }];
    }
}

// AppKit dispatches these actions on Blood's window thread. Defer window
// changes until the current AppKit event has returned to the Blood loop.
@interface VoiceStatus : NSObject
@property(strong) NSStatusItem *item;
@property(weak) NSWindow *window;
@property(strong) id globalFlagsMonitor;
@property(strong) id localFlagsMonitor;
@property BOOL clicked;
@property BOOL needsAccess;
@property BOOL openAccess;
@property NSPoint clickLocation;
@property NSUInteger revision;
@end

@implementation VoiceStatus
- (void)about:(id)sender {
    voice_status_about();
}

- (void)openAccessibility:(id)sender {
    self.openAccess = YES;
}

- (void)toggle:(NSStatusBarButton *)button {
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseUp || (event.modifierFlags & NSEventModifierFlagControl)) {
        NSMenu *menu = [[NSMenu alloc] init];
        if (self.needsAccess) {
            NSMenuItem *access = [menu addItemWithTitle:@"Enable Auto-Paste…" action:@selector(openAccessibility:) keyEquivalent:@""];
            access.target = self;
            [menu addItem:NSMenuItem.separatorItem];
        }
        NSMenuItem *about = [menu addItemWithTitle:@"About BixBD Voice" action:@selector(about:) keyEquivalent:@""];
        about.target = self;
        [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *quit = [menu addItemWithTitle:@"Quit Voice" action:@selector(terminate:) keyEquivalent:@"q"];
        quit.target = NSApp;
        [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMinY(button.bounds)) inView:button];
        return;
    }
    // Preserve Command-drag and use the center of the clicked icon. Its window
    // may belong to a different display when the menu bar is mirrored.
    if (event.modifierFlags & NSEventModifierFlagCommand) return;
    NSPoint point = NSEvent.mouseLocation;
    if (event.type == NSEventTypeLeftMouseDown && event.window == button.window) {
        NSPoint local = [button convertPoint:event.locationInWindow fromView:nil];
        point.x += NSMidX(button.bounds) - local.x;
    }
    self.clickLocation = point;
    self.clicked = YES;
}
@end

static VoiceStatus *status;

uint32_t voice_status_reduce_motion(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

uint32_t voice_status_dark(void) {
    @autoreleasepool {
        static NSAppearance *previous;
        static BOOL dark;
        NSAppearance *appearance = NSApplication.sharedApplication.effectiveAppearance;
        if (appearance != previous) {
            previous = appearance;
            dark = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]]
                    isEqualToString:NSAppearanceNameDarkAqua];
        }
        return dark;
    }
}

// Always occupy one square slot. Details stay in the tooltip and VoiceOver.
static void showIcon(NSString *symbol, NSColor *color, NSString *message) {
    NSStatusBarButton *button = status.item.button;
    if (!button) return;
    status.revision++;
    NSString *label = [@"Voice — " stringByAppendingString:message];
    NSImage *image = nil;
    if (symbol) {
        NSImageSymbolConfiguration *size = [NSImageSymbolConfiguration configurationWithPointSize:15 weight:NSFontWeightSemibold];
        // Filled SF Symbols have separate foreground and background layers.
        BOOL badge = [symbol hasSuffix:@".circle.fill"] || [symbol hasSuffix:@".triangle.fill"];
        NSImageSymbolConfiguration *palette = [NSImageSymbolConfiguration
            configurationWithPaletteColors:badge ? @[NSColor.blackColor, color] : @[color]];
        NSImage *glyph = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
        image = [glyph imageWithSymbolConfiguration:[size configurationByApplyingConfiguration:palette]];
        image.template = NO;
    }
    button.image = image ?: [NSImage imageNamed:@"VoiceStatus"] ?:
                   [NSImage imageWithSystemSymbolName:@"mic.fill" accessibilityDescription:label];
    button.toolTip = label;
    [button setAccessibilityLabel:label];
}

void voice_status_stage(uint32_t stage) {
    @autoreleasepool {
        switch (stage) {
            case 1: showIcon(@"waveform", NSColor.systemRedColor, @"Listening"); break;
            case 2: showIcon(@"hourglass", NSColor.systemCyanColor, @"Transcribing"); break;
            case 3: showIcon(@"mic", NSColor.systemCyanColor, @"Starting microphone"); break;
            default: showIcon(nil, nil, @"Ready"); break;
        }
    }
}

// Restore the logo only if no subsequent recording or result has superseded this one.
void voice_status_feedback(uint32_t code) {
    if (!status.item) return;
    @autoreleasepool {
        switch (code) {
            case 0: showIcon(@"doc.on.doc", NSColor.systemCyanColor, @"Copied"); break;
            case 1: showIcon(@"checkmark.circle.fill", NSColor.systemGreenColor, @"Paste sent"); break;
            case 2: showIcon(@"lock.fill", NSColor.systemOrangeColor, @"Allow Accessibility"); break;
            case 3: showIcon(@"exclamationmark.triangle.fill", NSColor.systemOrangeColor, @"Copied · Press ⌘V to paste"); break;
            case 4: showIcon(@"arrow.left.arrow.right.circle.fill", NSColor.systemOrangeColor, @"Copied · Focus changed"); break;
            default: showIcon(@"exclamationmark.circle.fill", NSColor.systemRedColor, @"Error · Click for details"); break;
        }
        NSLog(@"Voice delivery: %@", status.item.button.toolTip);
        NSUInteger revision = status.revision;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (status.revision == revision) voice_status_stage(0);
        });
    }
}

uint32_t voice_status_install(void) {
    NSFileManager *files = NSFileManager.defaultManager;
    [files createDirectoryAtURL:[files.homeDirectoryForCurrentUser URLByAppendingPathComponent:@".tinyasr-app"]
     withIntermediateDirectories:YES attributes:nil error:nil];
    @autoreleasepool {
        status = [VoiceStatus new];
        for (NSWindow *window in NSApp.windows) {
            if ([window.title isEqualToString:@"Voice"]) { status.window = window; break; }
        }
        // Suggest a position near Control Center on first launch. AppKit keeps
        // the user's own position after a Command-drag.
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"NSStatusItem Preferred Position Voice": @192}];
        status.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
        status.item.autosaveName = @"Voice";
        status.item.visible = YES;
        NSStatusBarButton *button = status.item.button;
        if (!button || !status.window) return 0;
        button.title = @"";
        button.imagePosition = NSImageOnly;
        button.target = status;
        button.action = @selector(toggle:);
        // Return to Blood on press, without waiting for AppKit to track mouse-up.
        [button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseUp];
        status.window.animationBehavior = NSWindowAnimationBehaviorNone;
        // Wake Blood's event loop immediately on Right Option transitions so idle
        // polling can stay infrequent without adding hotkey latency.
        void (^wake)(NSEvent *) = ^(NSEvent *event) {
            if (event.keyCode == kVK_RightOption || (event.modifierFlags & NSEventModifierFlagOption)) {
                NSEvent *ping = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                                   location:NSZeroPoint
                                              modifierFlags:0
                                                  timestamp:0
                                               windowNumber:0
                                                    context:nil
                                                    subtype:0
                                                      data1:0
                                                      data2:0];
                if (ping) [NSApp postEvent:ping atStart:NO];
            }
        };
        status.globalFlagsMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged handler:wake];
        status.localFlagsMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged handler:^NSEvent *(NSEvent *event) {
            wake(event);
            return event;
        }];
        voice_status_stage(0);
        return 1;
    }
}

void voice_status_set_access(uint32_t ready) {
    if (status) status.needsAccess = !ready;
}

// 0 = no action, 1 = reveal below the menu icon, 2 = hide, 4 = open Accessibility settings.
uint32_t voice_status_action(void) {
    if (status.openAccess) {
        status.openAccess = NO;
        return 4;
    }
    if (!status.clicked) return 0;
    status.clicked = NO;
    @autoreleasepool {
        NSWindow *window = status.window;
        if (window.isVisible && !window.isMiniaturized && window.isOnActiveSpace && !NSApp.hidden) return 2;
        // Set the initial opacity and position before the first visible frame.
        window.alphaValue = voice_status_reduce_motion() ? 1 : 0.82;
        // Mirrored menu bars can report a button window on a different display.
        NSPoint point = status.clickLocation;
        for (NSScreen *screen in NSScreen.screens) {
            if (!NSPointInRect(point, screen.frame) || (window.styleMask & NSWindowStyleMaskFullScreen)) continue;
            NSRect area = screen.visibleFrame;
            CGFloat width = NSWidth(window.frame);
            CGFloat x = MIN(point.x - width / 2, NSMaxX(area) - width - 8);
            CGFloat top = MIN(NSMaxY(area), NSMaxY(screen.frame) - NSStatusBar.systemStatusBar.thickness);
            [window setFrameTopLeftPoint:NSMakePoint(MAX(NSMinX(area) + 8, x), top - 6)];
            break;
        }
        if (NSApp.hidden) [NSApp unhideWithoutActivation];
        if (window.isMiniaturized) [window deminiaturize:nil];
        return 1;
    }
}

// The window is already interactive. Closing always yields focus immediately.
void voice_status_reveal(void) {
    NSWindow *window = status.window;
    if (!window || window.alphaValue == 1) return;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.075;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        window.animator.alphaValue = 1;
    } completionHandler:nil];
}

// Ordering out the last window alone can leave Voice receiving keyboard input.
void voice_status_yield_focus(void) {
    if (!status.window || status.window.visible) return;
    status.window.alphaValue = 1;
    if (NSApp.active) [NSApp hide:nil];
}

void voice_status_remove(void) {
    if (status.globalFlagsMonitor) [NSEvent removeMonitor:status.globalFlagsMonitor];
    if (status.localFlagsMonitor) [NSEvent removeMonitor:status.localFlagsMonitor];
    if (status.item) [NSStatusBar.systemStatusBar removeStatusItem:status.item];
    status = nil;
}

// Query the current state rather than installing an event tap. Right Option
// is separate from Left Option and only starts dictation on its own.
uint32_t voice_status_key_down(uint32_t right_option) {
    CGEventSourceStateID source = kCGEventSourceStateCombinedSessionState;
    if (!right_option) return CGEventSourceKeyState(source, kVK_Space);
    CGEventFlags flags = CGEventSourceFlagsState(source);
    CGEventFlags extra = kCGEventFlagMaskControl | kCGEventFlagMaskShift |
                         kCGEventFlagMaskCommand | NX_DEVICELALTKEYMASK;
    return (flags & kCGEventFlagMaskAlternate) && !(flags & extra) &&
           ((flags & NX_DEVICERALTKEYMASK) || CGEventSourceKeyState(source, kVK_RightOption));
}

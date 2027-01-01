// Run on a Mac with a logged-in GUI session. No microphone or clipboard access.
#import "../native/status.m"
#include <assert.h>

static void pump(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (until.timeIntervalSinceNow > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until
                                               inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
    }
}

static void checkSlot(CGFloat width, NSString *message) {
    pump(0.06);
    NSStatusBarButton *button = status.item.button;
    assert(button.image && button.title.length == 0);
    assert(button.imagePosition == NSImageOnly);
    assert(status.item.length == NSSquareStatusItemLength);
    assert(button.frame.size.width == width && width > 0);
    assert([button.toolTip containsString:message]);
    assert([button.accessibilityLabel isEqualToString:button.toolTip]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,300,240)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Voice";
        assert(voice_status_install());
        NSAttributedString *credits = voiceCredits();
        for (NSString *label in @[@"info.bixbd@gmail.com", @"bixbd.com", @"GitHub"]) {
            NSRange range = [credits.string rangeOfString:label];
            assert(range.location != NSNotFound);
            NSURL *link = [credits attribute:NSLinkAttributeName atIndex:range.location effectiveRange:nil];
            assert(link && [link.scheme isEqualToString:([label containsString:@"@"] ? @"mailto" : @"https")]);
        }
        pump(0.25);
        CGFloat width = status.item.button.frame.size.width;
        checkSlot(width, @"Ready");
        NSImage *brand = status.item.button.image;
        // The primary action must fire on press only. A release must not
        // toggle the window a second time or disturb the right-click menu.
        NSEventMask actions = NSEventMaskLeftMouseDown | NSEventMaskRightMouseUp;
        assert([status.item.button sendActionOn:actions] == actions);
        assert(window.animationBehavior == NSWindowAnimationBehaviorNone);
        status.clickLocation = NSEvent.mouseLocation;
        status.clicked = YES;
        assert(voice_status_action() == 1);
        assert(voice_status_action() == 0);
        voice_status_set_access(0);
        assert(status.needsAccess);
        [status openAccessibility:nil];
        assert(voice_status_action() == 4);
        assert(voice_status_action() == 0);
        voice_status_set_access(1);
        assert(!status.needsAccess);
        assert(window.alphaValue >= 0.8);
        if (voice_status_reduce_motion()) assert(window.alphaValue == 1);
        voice_status_reveal();
        pump(0.2);
        assert(window.alphaValue == 1);
        // Closing during a reveal leaves normal opacity for the next reopen.
        status.clicked = YES;
        assert(voice_status_action() == 1);
        voice_status_reveal();
        voice_status_yield_focus();
        assert(window.alphaValue == 1);
        voice_status_stage(3);
        checkSlot(width, @"Starting microphone");
        voice_status_stage(0);
        checkSlot(width, @"Ready");
        voice_status_stage(1);
        checkSlot(width, @"Listening");
        NSImage *record = status.item.button.image;
        assert(![record isEqual:brand]);
        voice_status_stage(2);
        checkSlot(width, @"Transcribing");
        assert(![status.item.button.image isEqual:record]);
        NSArray *details = @[@"Copied", @"Paste sent", @"Accessibility", @"⌘V", @"Focus changed", @"Error"];
        for (uint32_t i = 0; i < details.count; ++i) {
            voice_status_feedback(i);
            checkSlot(width, details[i]);
            assert(![status.item.button.image isEqual:brand]);
        }
        // Pending result timers must not replace a new recording.
        voice_status_stage(1);
        pump(2.3);
        checkSlot(width, @"Listening");
        voice_status_feedback(1);
        pump(2.3);
        checkSlot(width, @"Ready");
        printf("PASS: all menu icons occupy %.0f pt, no titles, timers verified\n", width);
        voice_status_remove();
        [window orderOut:nil];
    }
}

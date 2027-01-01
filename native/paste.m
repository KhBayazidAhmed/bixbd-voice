#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <unistd.h>

enum { Changed, Sent, Permission, Failed };

uint32_t voice_paste_trusted(void) {
    return AXIsProcessTrusted() || CGPreflightPostEventAccess();
}

uint32_t voice_paste_access(void) {
    BOOL allowed = voice_paste_trusted();
    if (!allowed) {
        NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
        allowed = AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
    }
    NSLog(@"Voice paste access: %@", allowed ? @"enabled" : @"pending");
    return allowed;
}

void voice_paste_open_settings(void) {
    @autoreleasepool {
        if (!voice_paste_trusted()) {
            NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
            AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
        }
        NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
        if (url) [NSWorkspace.sharedWorkspace openURL:url];
    }
}

uint32_t voice_paste_target(void) {
    @autoreleasepool {
        pid_t pid = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
        return pid > 0 && pid != getpid() ? (uint32_t)pid : 0;
    }
}

static id attribute(id element, CFStringRef name) {
    CFTypeRef value = NULL;
    if (element) AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, name, &value);
    return CFBridgingRelease(value);
}

static AXError tryPasteInRoot(id root, uint32_t pid, NSInteger generation) {
    id menu = [attribute(root, kAXChildrenAttribute) firstObject];
    for (id item in attribute(menu, kAXChildrenAttribute)) {
        NSString *key = attribute(item, kAXMenuItemCmdCharAttribute);
        if (![key.uppercaseString isEqualToString:@"V"]) continue;
        NSNumber *modifiers = attribute(item, kAXMenuItemCmdModifiersAttribute);
        if (![modifiers isEqualToNumber:@0] || ![attribute(item, kAXEnabledAttribute) boolValue]) continue;
        if (pid != voice_paste_target() || generation != NSPasteboard.generalPasteboard.changeCount)
            return kAXErrorInvalidUIElement;
        return AXUIElementPerformAction((__bridge AXUIElementRef)item, kAXPressAction);
    }
    return kAXErrorActionUnsupported;
}

// Use the application's own Paste action where available. The keyboard
// equivalent works across menu languages, including in Electron editors.
static AXError pasteMenu(uint32_t pid, NSInteger generation) {
    AXUIElementRef ref = AXUIElementCreateApplication((pid_t)pid);
    AXUIElementSetMessagingTimeout(ref, 0.12);
    id app = CFBridgingRelease(ref);
    id bar = attribute(app, kAXMenuBarAttribute);
    NSArray *roots = attribute(bar, kAXChildrenAttribute);
    // Check the standard Edit menu slot (Apple, App, File, Edit) first to avoid
    // scanning earlier menus on every paste.
    NSUInteger fastIndex = roots.count > 3 ? 3 : NSNotFound;
    if (fastIndex != NSNotFound) {
        AXError outcome = tryPasteInRoot(roots[fastIndex], pid, generation);
        if (outcome != kAXErrorActionUnsupported) return outcome;
    }
    for (NSUInteger i = 1; i < roots.count; ++i) {
        if (i == fastIndex) continue;
        AXError outcome = tryPasteInRoot(roots[i], pid, generation);
        if (outcome != kAXErrorActionUnsupported) return outcome;
    }
    return kAXErrorActionUnsupported;
}

static BOOL modifiersDown(void) {
    CGEventFlags flags = CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
    return (flags & (kCGEventFlagMaskControl | kCGEventFlagMaskAlternate |
                     kCGEventFlagMaskCommand | kCGEventFlagMaskShift)) != 0;
}

// Some editors require a full key sequence, including the modifier transitions.
static uint32_t shortcut(uint32_t pid, NSInteger generation) {
    if (!CGPreflightPostEventAccess() && !AXIsProcessTrusted()) return Permission;
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    if (!source) return Failed;
    CGKeyCode keys[] = {kVK_Command, kVK_ANSI_V, kVK_ANSI_V, kVK_Command};
    CGEventRef events[4] = {};
    uint32_t result = Sent;
    for (int i = 0; i < 4; ++i) {
        events[i] = CGEventCreateKeyboardEvent(source, keys[i], i < 2);
        if (!events[i]) { result = Failed; break; }
        CGEventSetFlags(events[i], i < 3 ? kCGEventFlagMaskCommand : 0);
    }
    if (result == Sent) {
        if (pid != voice_paste_target() || generation != NSPasteboard.generalPasteboard.changeCount || modifiersDown()) {
            result = Changed;
        } else {
            for (int i = 0; i < 4; ++i) {
                CGEventPost(kCGHIDEventTap, events[i]);
                if (i < 3) usleep(5000);
            }
        }
    }
    for (int i = 0; i < 4; ++i) if (events[i]) CFRelease(events[i]);
    CFRelease(source);
    return result;
}

uint32_t voice_paste_send(uint32_t target) {
    @autoreleasepool {
        if (!target || target != voice_paste_target()) return Changed;
        NSInteger generation = NSPasteboard.generalPasteboard.changeCount;
        usleep(15000);
        for (int i = 0; i < 20 && modifiersDown(); i++) usleep(10000);
        if (target != voice_paste_target() || generation != NSPasteboard.generalPasteboard.changeCount)
            return Changed;
        if (AXIsProcessTrusted()) {
            AXError outcome = pasteMenu(target, generation);
            if (outcome == kAXErrorSuccess) {
                NSLog(@"Voice paste: menu action accepted");
                return Sent;
            }
            // A timed-out action may still execute. Avoid inserting twice.
            if (outcome == kAXErrorCannotComplete) return Failed;
        }
        uint32_t result = shortcut(target, generation);
        NSLog(@"Voice paste: keyboard result %u", result);
        return result;
    }
}

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <ServiceManagement/ServiceManagement.h>

@interface RettangoloDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(nonatomic, strong) NSStatusItem *statusItem;
@property(nonatomic, strong) NSMutableArray *hotkeys;
@property(nonatomic, strong) NSURL *coreURL;
@property(nonatomic, copy) NSString *shortcutStatus;
@property(nonatomic, strong) NSMenuItem *loginItem;
- (void)applyMode:(UInt32)mode;
@end

static OSStatus hotkeyPressed(EventHandlerCallRef next, EventRef event, void *userData) {
    EventHotKeyID hotkeyID = {0};
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(hotkeyID), NULL, &hotkeyID) == noErr) {
        NSLog(@"hotkey callback fired: id=%u", hotkeyID.id);
        [(__bridge RettangoloDelegate *)userData applyMode:hotkeyID.id];
    } else {
        NSLog(@"hotkey callback received an event without an ID");
    }
    return noErr;
}

@implementation RettangoloDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    self.hotkeys = [NSMutableArray array];
    self.coreURL = [[NSBundle mainBundle].resourceURL URLByAppendingPathComponent:@"rettangolo-core"];
    if (@available(macOS 13.0, *)) [self removeLegacyLoginAgent];
    [self requestAccessibilityIfNeeded];
    [self registerHotkeys];
    [self installMenuBarItem];
}

- (void)installMenuBarItem {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    self.statusItem.button.title = @"▣";
    self.statusItem.button.toolTip = @"rettangolo window manager";
    NSMenu *menu = [[NSMenu alloc] init];
    menu.delegate = self;
    [menu addItem:[[NSMenuItem alloc] initWithTitle:self.shortcutStatus action:nil keyEquivalent:@""]];
    [menu addItem:[NSMenuItem separatorItem]];
    NSArray *titles = @[@"Left half   ^⌥←", @"Right half   ^⌥→", @"Top half   ^⌥↑", @"Bottom half   ^⌥↓", @"Maximize   ^⌥⏎"];
    for (NSString *title in titles) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
        item.enabled = NO;
        [menu addItem:item];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    self.loginItem = [[NSMenuItem alloc] initWithTitle:@"Open rettangolo at login" action:@selector(toggleLoginItem:) keyEquivalent:@""];
    self.loginItem.target = self;
    [menu addItem:self.loginItem];
    [self updateLoginItem];
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *quit = [[NSMenuItem alloc] initWithTitle:@"Quit rettangolo" action:@selector(quit) keyEquivalent:@"q"];
    quit.target = self;
    [menu addItem:quit];
    self.statusItem.menu = menu;
}

- (void)registerHotkeys {
    EventTypeSpec type = {kEventClassKeyboard, kEventHotKeyPressed};
    OSStatus handlerStatus = InstallEventHandler(GetApplicationEventTarget(), hotkeyPressed, 1, &type, (__bridge void *)self, NULL);
    const UInt32 keyCodes[] = {123, 124, 126, 125, 36};
    const char *names[] = {"Left", "Right", "Up", "Down", "Return"};
    NSMutableArray<NSString *> *failures = [NSMutableArray array];
    if (handlerStatus != noErr) [failures addObject:[NSString stringWithFormat:@"event handler (%d)", (int)handlerStatus]];
    for (UInt32 index = 0; index < 5; index++) {
        EventHotKeyID identifier = {0x52545447, index + 1};
        EventHotKeyRef reference = NULL;
        OSStatus status = RegisterEventHotKey(keyCodes[index], controlKey | optionKey, identifier, GetApplicationEventTarget(), 0, &reference);
        if (status == noErr && reference) {
            [self.hotkeys addObject:[NSValue valueWithPointer:reference]];
        } else {
            [failures addObject:[NSString stringWithFormat:@"%@ (%d)", @(names[index]), (int)status]];
        }
    }
    self.shortcutStatus = failures.count == 0
        ? @"Keyboard shortcuts"
        : [NSString stringWithFormat:@"Hotkey registration failed: %@", [failures componentsJoinedByString:@", "]];
    NSLog(@"%@", self.shortcutStatus);
}

- (void)applyMode:(UInt32)mode {
    NSRunningApplication *frontmost = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (!frontmost || !frontmost.bundleIdentifier) { NSLog(@"hotkey %u: could not identify the frontmost app", mode); return; }
    if (frontmost.processIdentifier == NSRunningApplication.currentApplication.processIdentifier) { NSLog(@"hotkey %u: rettangolo is frontmost; focus a window in the app you want to move", mode); return; }
    if (@available(macOS 27.3, *)) {
        BOOL globalTrusted = AXIsProcessTrusted();
        NSDictionary *options = @{
            (__bridge NSString *)kAXTrustedCheckOptionTargetBundleIdentifier: frontmost.bundleIdentifier,
            (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES
        };
        BOOL targetTrusted = AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
        NSLog(@"hotkey %u: trust status for %@ (%@): global=%@ target=%@", mode, frontmost.localizedName, frontmost.bundleIdentifier, globalTrusted ? @"yes" : @"no", targetTrusted ? @"yes" : @"no");
        if (!targetTrusted) NSLog(@"hotkey %u: trying the Accessibility request directly", mode);
    } else if (!AXIsProcessTrusted()) {
        NSLog(@"hotkey %u: Accessibility permission is not active for rettangolo", mode);
        [self requestAccessibilityIfNeeded];
        return;
    }
    AXUIElementRef app = AXUIElementCreateApplication(frontmost.processIdentifier);
    CFTypeRef focused = NULL;
    AXError error = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute, &focused);
    CFRelease(app);
    if (error != kAXErrorSuccess || !focused) { NSLog(@"hotkey %u: focused window lookup for %@ failed (AXError %d)", mode, frontmost.localizedName, (int)error); return; }
    AXUIElementRef window = (AXUIElementRef)focused;
    CFTypeRef positionRef = NULL, sizeRef = NULL;
    AXError positionError = AXUIElementCopyAttributeValue(window, kAXPositionAttribute, &positionRef);
    AXError sizeError = AXUIElementCopyAttributeValue(window, kAXSizeAttribute, &sizeRef);
    if (positionError != kAXErrorSuccess || sizeError != kAXErrorSuccess) {
        if (positionRef) CFRelease(positionRef);
        if (sizeRef) CFRelease(sizeRef);
        NSLog(@"hotkey %u: could not read %@ window frame (position AXError %d, size AXError %d)", mode, frontmost.localizedName, (int)positionError, (int)sizeError);
        CFRelease(focused);
        return;
    }
    CGPoint origin = CGPointZero;
    CGSize dimensions = CGSizeZero;
    BOOL valid = AXValueGetValue((AXValueRef)positionRef, kAXValueCGPointType, &origin) && AXValueGetValue((AXValueRef)sizeRef, kAXValueCGSizeType, &dimensions);
    CFRelease(positionRef); CFRelease(sizeRef);
    if (!valid) { NSLog(@"hotkey %u: focused window frame has an unexpected AXValue type", mode); CFRelease(focused); return; }
    CGFloat mainTop = NSScreen.screens.firstObject.frame.size.height + NSScreen.screens.firstObject.frame.origin.y;
    CGPoint center = CGPointMake(origin.x + dimensions.width / 2, mainTop - origin.y - dimensions.height / 2);
    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens) if (NSPointInRect(center, candidate.frame)) { screen = candidate; break; }
    if (!screen) { NSLog(@"hotkey %u: could not find a screen for focused window", mode); CFRelease(focused); return; }
    NSRect visible = screen.visibleFrame;
    CGFloat screenY = mainTop - NSMaxY(visible);
    NSArray *arguments = @[[self modeName:mode], [NSString stringWithFormat:@"%.4f", visible.origin.x], [NSString stringWithFormat:@"%.4f", screenY], [NSString stringWithFormat:@"%.4f", visible.size.width], [NSString stringWithFormat:@"%.4f", visible.size.height]];
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = self.coreURL;
    task.arguments = arguments;
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    NSError *taskError = nil;
    if (![task launchAndReturnError:&taskError]) { NSLog(@"rettangolo could not run its Blood layout core: %@", taskError); CFRelease(focused); return; }
    NSData *data = [[pipe.fileHandleForReading readDataToEndOfFile] copy];
    [task waitUntilExit];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSArray<NSString *> *parts = [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray<NSNumber *> *values = [NSMutableArray array];
    for (NSString *part in parts) if (part.length) { NSScanner *scanner = [NSScanner scannerWithString:part]; double value; if ([scanner scanDouble:&value] && scanner.isAtEnd) [values addObject:@(value)]; }
    if (task.terminationStatus == 0 && values.count == 4) {
        CGPoint targetOrigin = CGPointMake(values[0].doubleValue, values[1].doubleValue);
        CGSize targetSize = CGSizeMake(values[2].doubleValue, values[3].doubleValue);
        AXValueRef targetPosition = AXValueCreate(kAXValueCGPointType, &targetOrigin);
        AXValueRef targetDimensions = AXValueCreate(kAXValueCGSizeType, &targetSize);
        if (targetPosition && targetDimensions) {
            AXError moveError = AXUIElementSetAttributeValue(window, kAXPositionAttribute, targetPosition);
            AXError resizeError = AXUIElementSetAttributeValue(window, kAXSizeAttribute, targetDimensions);
            NSLog(@"hotkey %u: %@ target frame %@; move AXError %d, resize AXError %d", mode, frontmost.localizedName, NSStringFromRect(NSMakeRect(targetOrigin.x, targetOrigin.y, targetSize.width, targetSize.height)), (int)moveError, (int)resizeError);
        }
        if (targetPosition) CFRelease(targetPosition);
        if (targetDimensions) CFRelease(targetDimensions);
    } else {
        NSLog(@"hotkey %u: Blood layout failed (exit %d, output %@)", mode, (int)task.terminationStatus, text ?: @"<no output>");
    }
    CFRelease(focused);
}

- (NSString *)modeName:(UInt32)mode {
    switch (mode) { case 1: return @"left"; case 2: return @"right"; case 3: return @"up"; case 4: return @"down"; default: return @"maximize"; }
}

- (void)requestAccessibilityIfNeeded {
    if (@available(macOS 27.3, *)) return;
    NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

- (void)updateLoginItem {
    if (@available(macOS 13.0, *)) {
        SMAppServiceStatus status = SMAppService.mainAppService.status;
        self.loginItem.state = (status == SMAppServiceStatusEnabled || status == SMAppServiceStatusRequiresApproval)
            ? NSControlStateValueOn : NSControlStateValueOff;
        return;
    }
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents/dev.rettangolo.app.plist"];
    self.loginItem.state = [[NSFileManager defaultManager] fileExistsAtPath:path] ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [self updateLoginItem];
}

- (void)toggleLoginItem:(NSMenuItem *)sender {
    if (@available(macOS 13.0, *)) {
        SMAppService *service = SMAppService.mainAppService;
        NSError *error = nil;
        BOOL success = sender.state == NSControlStateValueOff
            ? [service registerAndReturnError:&error]
            : [service unregisterAndReturnError:&error];
        if (!success) {
            NSLog(@"rettangolo could not update Open at Login: %@", error);
            if (error) [[NSAlert alertWithError:error] runModal];
        }
        [self updateLoginItem];
        if (service.status == SMAppServiceStatusRequiresApproval) {
            [SMAppService openSystemSettingsLoginItems];
        }
        return;
    }
    NSString *directory = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents"];
    NSString *path = [directory stringByAppendingPathComponent:@"dev.rettangolo.app.plist"];
    NSError *error = nil;
    if (sender.state == NSControlStateValueOff) {
        NSDictionary *agent = @{ @"Label": @"dev.rettangolo.app", @"ProgramArguments": @[[NSBundle.mainBundle.executableURL path]], @"RunAtLoad": @YES, @"KeepAlive": @NO };
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&error];
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:agent format:NSPropertyListXMLFormat_v1_0 options:0 error:&error];
        if (data && ![data writeToFile:path options:NSDataWritingAtomic error:&error]) data = nil;
        if (!data) NSLog(@"rettangolo could not enable Open at Login: %@", error);
    } else if (![[NSFileManager defaultManager] removeItemAtPath:path error:&error]) {
        NSLog(@"rettangolo could not disable Open at Login: %@", error);
    }
    [self updateLoginItem];
}

- (void)removeLegacyLoginAgent {
    NSString *directory = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents"];
    NSString *path = [directory stringByAppendingPathComponent:@"dev.rettangolo.app.plist"];
    NSError *error = nil;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path] && ![[NSFileManager defaultManager] removeItemAtPath:path error:&error]) NSLog(@"rettangolo could not remove its legacy login agent: %@", error);
}

- (void)openAccessibilitySettings {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}
- (void)quit { [NSApp terminate:nil]; }
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        RettangoloDelegate *delegate = [[RettangoloDelegate alloc] init];
        application.delegate = delegate;
        [application run];
    }
    return 0;
}

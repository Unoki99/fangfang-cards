#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// The iPad app on a Mac: UIKit sometimes throws an exception of its own while a scroll with the wheel or trackpad is
// being handed out to the gestures under the pointer (one of them is asked whether it wants the scroll), and that ended
// the app. Here the gesture that throws just doesn't get that scroll; the others do, so the page still scrolls. What
// happened goes to CrashLog (設定 → 當機紀錄). (In Objective-C because Swift can't catch these.) Not on iPhone or iPad.

typedef BOOL (*FFShould)(id, SEL, UIEvent *);
typedef void (*FFSend)(id, SEL, UIEvent *);
static FFShould ffShould;
static FFSend ffSend;

static void ffCaught(NSException *e, id who) {
    // (each kind once: a scroll is many events)
    static NSMutableSet *told;
    if (!told) told = [[NSMutableSet alloc] init];
    NSString *kind = [NSString stringWithFormat:@"%@ %@ %@", e.name, e.reason, who ? NSStringFromClass([who class]) : @"-"];
    if ([told containsObject:kind]) return;
    [told addObject:kind];
    NSMutableString *t = [NSMutableString stringWithString:kind];
    if ([who isKindOfClass:[UIGestureRecognizer class]]) {
        [t appendString:@"\n"];
        for (UIView *v = [(UIGestureRecognizer *)who view]; v; v = v.superview) [t appendFormat:@"%@ < ", NSStringFromClass([v class])];
    }
    [t appendFormat:@"\n%@", [e.callStackSymbols componentsJoinedByString:@"\n"]];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ffScrollCaught" object:nil userInfo:@{@"text": t}];
}

static BOOL ffShouldReceive(id self, SEL cmd, UIEvent *event) {
    if (event.type != UIEventTypeScroll) return ffShould(self, cmd, event);
    @try { return ffShould(self, cmd, event); }
    @catch (NSException *e) { ffCaught(e, self); return NO; }
}

static void ffSendEvent(id self, SEL cmd, UIEvent *event) {
    if (event.type != UIEventTypeScroll) { ffSend(self, cmd, event); return; }
    @try { ffSend(self, cmd, event); }
    @catch (NSException *e) { ffCaught(e, nil); }
}

@interface FFScrollGuard : NSObject
@end

@implementation FFScrollGuard
+ (void)load {
    if (![NSProcessInfo processInfo].isiOSAppOnMac) return;
    Method m = class_getInstanceMethod([UIGestureRecognizer class], NSSelectorFromString(@"_internalShouldReceiveEvent:"));
    if (m) ffShould = (FFShould)method_setImplementation(m, (IMP)ffShouldReceive);
    Method s = class_getInstanceMethod([UIApplication class], @selector(sendEvent:));
    if (s) ffSend = (FFSend)method_setImplementation(s, (IMP)ffSendEvent);
}
@end

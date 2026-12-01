//
//  JFWTestSupport.m
//  JFWTimeLineViewTests
//

#import "JFWTestSupport.h"

@implementation JFWTestCase
- (void)setUp {
    [super setUp];
    [NSApplication sharedApplication];   // windows and cursors need an application object
}
@end

NSEvent *JFWMouseEvent(NSEventType type, NSPoint windowPoint, NSWindow *window, NSEventModifierFlags flags) {
    return [NSEvent mouseEventWithType:type location:windowPoint modifierFlags:flags timestamp:0
                          windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
}

void JFWDrag(NSView *view, NSWindow *window, NSPoint from, NSPoint to, NSEventModifierFlags flags) {
    NSPoint a = [view convertPoint:from toView:nil], b = [view convertPoint:to toView:nil];
    [view mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, window, flags)];
    [view mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, window, flags)];
    [view mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, window, flags)];
}

NSValue *JFWRangeValue(double start, double duration) {
    JFWTimeRange r = { start, duration };
    return [NSValue valueWithBytes:&r objCType:@encode(JFWTimeRange)];
}

JFWTimeRange JFWRangeFromValue(NSValue *value) {
    JFWTimeRange r;
    [value getValue:&r];
    return r;
}

NSView *JFWFindView(NSView *root, NSString *className) {
    if ([NSStringFromClass(root.class) isEqual:className]) return root;
    for (NSView *sub in root.subviews) {
        NSView *found = JFWFindView(sub, className);
        if (found) return found;
    }
    return nil;
}

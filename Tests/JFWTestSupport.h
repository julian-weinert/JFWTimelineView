//
//  JFWTestSupport.h
//  JFWTimeLineViewTests
//
//  Helpers shared by the unit tests: window-less event delivery, a CHECK macro with printf-style
//  string-literal messages, and a base class that makes sure NSApplication exists.
//

#import <XCTest/XCTest.h>
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "JFWTimelineView.h"
#import "JFWTimelineView+Internal.h"

/// CHECK(condition, "message %d", value): XCTAssertTrue with a C-string-literal format.
#define CHECK(c, fmt, ...) XCTAssertTrue((c), @fmt, ##__VA_ARGS__)

@interface JFWTestCase : XCTestCase
@end

/// A left-mouse event at a window point (the windows in these tests are never shown).
NSEvent *JFWMouseEvent(NSEventType type, NSPoint windowPoint, NSWindow *window, NSEventModifierFlags flags);

/// Mouse down at `from`, one drag to `to`, mouse up there. Points are in `view`'s coordinates and the
/// events are delivered straight to `view`.
void JFWDrag(NSView *view, NSWindow *window, NSPoint from, NSPoint to, NSEventModifierFlags flags);

/// An NSValue holding a JFWTimeRange, for building simple in-memory data sources.
NSValue *JFWRangeValue(double start, double duration);
JFWTimeRange JFWRangeFromValue(NSValue *value);

/// Depth-first search of a view tree for a view of the given class name.
NSView *JFWFindView(NSView *root, NSString *className);

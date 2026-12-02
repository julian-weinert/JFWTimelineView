//
//  JFWTimelineItemView.m
//  JFWTimelineView
//

#import "JFWTimelineItemView.h"

@implementation JFWTimelineItemView

- (BOOL)isOpaque { return NO; }
- (BOOL)isFlipped { return YES; }

/// Items handle no mouse events themselves: AppKit passes them up the responder chain to the
/// timeline's content view, which runs selection, moving and resizing.
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (BOOL)isResizable { return NO; }
- (BOOL)allowsTrackChange { return YES; }

- (void)setSelected:(BOOL)selected {
    if (_selected == selected) return;
    _selected = selected;
    self.needsDisplay = YES;
}

- (void)setLocked:(BOOL)locked {
    if (_locked == locked) return;
    _locked = locked;
    self.needsDisplay = YES;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.indexPath = nil;
    _selected = NO;
    _locked = NO;
    self.needsDisplay = YES;
}

@end

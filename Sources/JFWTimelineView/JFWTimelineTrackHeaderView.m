//
//  JFWTimelineTrackHeaderView.m
//  JFWTimelineView
//

#import "JFWTimelineTrackHeaderView.h"

@implementation JFWTimelineTrackHeaderView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) _title = @"";
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)setTitle:(NSString *)title {
    NSString *t = title ?: @"";
    if ([_title isEqualToString:t]) return;
    _title = [t copy];
    self.needsDisplay = YES;
}

- (void)setColor:(NSColor *)color {
    if ([_color isEqual:color]) return;
    _color = color;
    self.needsDisplay = YES;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _track = -1;
    _title = @"";
    _color = nil;
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = self.bounds;
    [[NSColor colorWithWhite:0.21 alpha:1] setFill];
    NSRectFill(b);

    if (_color) {
        [_color setFill];
        NSRectFill(NSMakeRect(0, 0, 4, b.size.height));
    }

    static NSDictionary *attrs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineBreakMode = NSLineBreakByTruncatingTail;
        attrs = @{ NSFontAttributeName: [NSFont systemFontOfSize:12 weight:NSFontWeightMedium],
                   NSForegroundColorAttributeName: [NSColor colorWithWhite:0.88 alpha:1],
                   NSParagraphStyleAttributeName: ps };
    });
    if (_title.length) {
        CGFloat h = [_title sizeWithAttributes:attrs].height;
        [_title drawInRect:NSMakeRect(14, floor((b.size.height - h) / 2), MAX(0, b.size.width - 22), h) withAttributes:attrs];
    }

    [[NSColor colorWithWhite:0.07 alpha:1] setFill];
    NSRectFill(NSMakeRect(0, b.size.height - 1, b.size.width, 1));       // bottom divider
    NSRectFill(NSMakeRect(b.size.width - 1, 0, 1, b.size.height));       // right divider
}

@end

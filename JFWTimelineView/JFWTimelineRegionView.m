//
//  JFWTimelineRegionView.m
//  JFWTimelineView
//

#import "JFWTimelineRegionView.h"

static const CGFloat kLockIconWidth = 8;

@implementation JFWTimelineRegionView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _color = [NSColor colorWithCalibratedRed:0.30 green:0.62 blue:0.95 alpha:1];
        _title = @"";
        _titleHeight = 15;
    }
    return self;
}

- (BOOL)isResizable { return YES; }

- (void)setColor:(NSColor *)color {
    if ([_color isEqual:color]) return;
    _color = color;
    self.needsDisplay = YES;
}

- (void)setTitle:(NSString *)title {
    NSString *t = title ?: @"";
    if ([_title isEqualToString:t]) return;
    _title = [t copy];
    self.needsDisplay = YES;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _title = @"";
}

- (NSRect)contentRect {
    NSRect b = self.bounds;
    CGFloat t = MIN(_titleHeight, b.size.height);
    return NSMakeRect(b.origin.x, b.origin.y + t, b.size.width, b.size.height - t);
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    NSRect itemRect = self.bounds;
    NSRect bounds = NSInsetRect(itemRect, 0.5, 0.5);
    if (bounds.size.width < 1 || bounds.size.height < 1) return;

    NSColor *base = [self.color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: self.color;
    NSColor *headerColor = self.selected ? [base blendedColorWithFraction:0.35 ofColor:NSColor.whiteColor] : base;
    NSColor *bodyColor = self.selected
        ? [base blendedColorWithFraction:0.15 ofColor:NSColor.whiteColor]
        : [base blendedColorWithFraction:0.62 ofColor:NSColor.blackColor];

    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:4 yRadius:4];

    [NSGraphicsContext saveGraphicsState];
    [shape addClip];

    // Body
    [bodyColor setFill];
    NSRectFill(itemRect);

    // Content (waveform etc.)
    NSRect content = self.contentRect;
    if (content.size.height > 0) {
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(content);
        [self drawContentInRect:content dirtyRect:NSIntersectionRect(dirtyRect, content)];
        [NSGraphicsContext restoreGraphicsState];
    }

    // Title strip (the view is flipped: top of the view is y == 0)
    CGFloat th = MIN(self.titleHeight, itemRect.size.height);
    if (th > 0) {
        NSRect strip = NSMakeRect(itemRect.origin.x, itemRect.origin.y, itemRect.size.width, th);
        [headerColor setFill];
        NSRectFill(strip);

        if (strip.size.width > 18 && self.title.length) {
            static NSDictionary *attrs;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
                ps.lineBreakMode = NSLineBreakByTruncatingTail;
                attrs = @{ NSFontAttributeName: [NSFont systemFontOfSize:10 weight:NSFontWeightSemibold],
                           NSForegroundColorAttributeName: [NSColor colorWithWhite:0.06 alpha:0.9],
                           NSParagraphStyleAttributeName: ps };
            });
            const CGFloat indent = (self.locked && strip.size.width > 18 + kLockIconWidth + 4) ? kLockIconWidth + 4 : 0;   // the lock icon sits left of the title
            NSRect textRect = NSMakeRect(5 + indent, strip.origin.y + 1, strip.size.width - 8 - indent, th - 2);
            [self.title drawInRect:textRect withAttributes:attrs];
        }
    }
    if (self.locked) {   // the whole region a little darker
        [[NSColor colorWithWhite:0 alpha:0.22] setFill];
        NSRectFillUsingOperation(itemRect, NSCompositingOperationSourceOver);
    }
    [NSGraphicsContext restoreGraphicsState];
    if (self.locked && th > 0 && itemRect.size.width > 18 + kLockIconWidth + 4) {
        [self drawLockIconInRect:NSMakeRect(5, itemRect.origin.y, kLockIconWidth, th)];
    }

    // Outline
    if (self.selected) {
        [[NSColor colorWithWhite:1 alpha:0.95] setStroke];
        shape.lineWidth = 1.5;
    } else {
        [[NSColor colorWithWhite:0 alpha:0.45] setStroke];
        shape.lineWidth = 1;
    }
    [shape stroke];
}

/// A small padlock (body and shackle), centred vertically in `rect`, in the title's colour.
- (void)drawLockIconInRect:(NSRect)rect {
    const CGFloat bodyW = 8, bodyH = 6, shackleR = 2.4;
    const CGFloat x = NSMinX(rect) + (rect.size.width - bodyW) / 2;
    const CGFloat bodyTop = NSMidY(rect) - 0.5;   // the view is flipped: y grows downwards
    const CGFloat cx = x + bodyW / 2;
    [[NSColor colorWithWhite:0.06 alpha:0.9] set];
    NSBezierPath *shackle = [NSBezierPath bezierPath];
    shackle.lineWidth = 1.4;
    [shackle moveToPoint:NSMakePoint(cx - shackleR, bodyTop)];
    [shackle lineToPoint:NSMakePoint(cx - shackleR, bodyTop - 1.2)];
    [shackle appendBezierPathWithArcWithCenter:NSMakePoint(cx, bodyTop - 1.2) radius:shackleR startAngle:180 endAngle:360 clockwise:NO];   // over the top
    [shackle lineToPoint:NSMakePoint(cx + shackleR, bodyTop)];
    [shackle stroke];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, bodyTop, bodyW, bodyH) xRadius:1.2 yRadius:1.2] fill];
}

- (void)drawContentInRect:(NSRect)contentRect dirtyRect:(NSRect)dirtyRect {
    // Default: nothing.
}

@end

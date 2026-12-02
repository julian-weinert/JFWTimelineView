//
//  AppDelegate.m
//  JFWTimelineViewDemo
//
//  Builds the demo window (placeholder area on top, timeline + transport at the bottom) and
//  acts as data source / delegate of the timeline. UI is created in code, no nib.
//

#import "AppDelegate.h"
#import "JFWTimelineView.h"
#import "DemoModel.h"
#import "DemoRegionView.h"
#import <QuartzCore/QuartzCore.h>

static NSString *const kRegionIdentifier = @"region";
static NSString *const kMarkerIdentifier = @"marker";
static NSString *const kHeaderIdentifier = @"trackHeader";
static const CGFloat kMarkerLaneHeight = 24;

#pragma mark - Placeholder

@interface PlaceholderView : NSView
@end

@implementation PlaceholderView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:0.23 alpha:1]
                                                  endingColor:[NSColor colorWithWhite:0.17 alpha:1]];
    [g drawInRect:self.bounds angle:90];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{ NSFontAttributeName: [NSFont systemFontOfSize:15 weight:NSFontWeightMedium],
                             NSForegroundColorAttributeName: [NSColor colorWithWhite:1 alpha:0.28],
                             NSParagraphStyleAttributeName: ps };
    NSString *text = @"Placeholder: mixer / inspector / library";
    NSRect r = NSMakeRect(0, NSMidY(self.bounds) - 10, self.bounds.size.width, 24);
    [text drawInRect:r withAttributes:attrs];
}
@end

#pragma mark - Zoom slider

/// Brackets a slider drag in a zoom session, so the pivot is chosen once when the drag begins.
/// -[NSSlider mouseDown:] runs the whole tracking loop and returns on mouse-up.
@interface ZoomSlider : NSSlider
@property (nonatomic, weak) JFWTimelineView *timeline;
@end

@implementation ZoomSlider
- (void)mouseDown:(NSEvent *)event {
    [self.timeline beginZoom];
    [super mouseDown:event];
    [self.timeline endZoom];
}
@end

#pragma mark - App delegate

@interface AppDelegate () <NSSplitViewDelegate, JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@end

@implementation AppDelegate {
    NSWindow *_window;
    JFWTimelineView *_timeline;
    DemoModel *_model;

    NSButton *_playButton;
    NSTextField *_timeLabel;
    NSSlider *_zoomSlider;

    NSTimer *_timer;
    BOOL _playing;
    NSButton *_followButton;   // shows -[JFWTimelineView following], writes followsPlayhead
    CFTimeInterval _lastTick;
    JFWTime _time;
}

#pragma mark Launch

- (void)applicationWillFinishLaunching:(NSNotification *)notification {
    [self buildMenu];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _model = [DemoModel sampleModel];
    [self buildWindow];
    [NSApp activateIgnoringOtherApps:YES];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }

- (void)buildMenu {
    NSMenu *main = [[NSMenu alloc] init];
    NSString *appName = NSProcessInfo.processInfo.processName;

    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:[@"Quit " stringByAppendingString:appName] action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    [main addItem:appItem];

    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSMenuItem *del = [edit addItemWithTitle:@"Delete" action:@selector(delete:) keyEquivalent:@"\b"];
    del.keyEquivalentModifierMask = 0;
    NSMenuItem *lock = [edit addItemWithTitle:@"Lock / Unlock" action:@selector(toggleLock:) keyEquivalent:@"l"];
    lock.target = self;
    editItem.submenu = edit;
    [main addItem:editItem];

    NSMenuItem *transportItem = [[NSMenuItem alloc] init];
    NSMenu *transport = [[NSMenu alloc] initWithTitle:@"Transport"];
    NSMenuItem *play = [transport addItemWithTitle:@"Play / Pause" action:@selector(togglePlay:) keyEquivalent:@" "];
    play.keyEquivalentModifierMask = 0;
    play.target = self;
    NSMenuItem *rewind = [transport addItemWithTitle:@"Return to Start" action:@selector(rewind:) keyEquivalent:@"\r"];
    rewind.keyEquivalentModifierMask = 0;
    rewind.target = self;
    transportItem.submenu = transport;
    [main addItem:transportItem];

    NSApp.mainMenu = main;
}

#pragma mark Window

- (NSButton *)toolbarButtonWithSymbol:(NSString *)symbol action:(SEL)action {
    NSButton *b = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]
                                     target:self
                                     action:action];
    b.bezelStyle = NSBezelStyleTexturedRounded;
    b.imagePosition = NSImageOnly;
    return b;
}

- (void)buildWindow {
    NSRect frame = NSMakeRect(0, 0, 1180, 720);
    _window = [[NSWindow alloc] initWithContentRect:frame
                                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                    NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    _window.title = @"JFWTimelineView Demo";
    _window.minSize = NSMakeSize(640, 480);
    _window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [_window center];

    // Vertical split: info/placeholder area on top, transport bar + timeline at the bottom.
    // The bottom pane keeps its height when the window is resized (the timeline stays pinned to
    // the bottom edge); the divider can be dragged to resize the timeline vertically.
    const CGFloat barHeight = 36;
    const CGFloat trackHeight = 76;
    const CGFloat timelineHeight = 40 + kMarkerLaneHeight + 3 * trackHeight + 40;
    const CGFloat bottomHeight = barHeight + timelineHeight;

    NSSplitView *split = [[NSSplitView alloc] initWithFrame:[_window.contentView bounds]];
    split.vertical = NO;
    split.dividerStyle = NSSplitViewDividerStyleThin;
    split.delegate = self;
    split.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    PlaceholderView *placeholder = [[PlaceholderView alloc]
        initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height - bottomHeight - 1)];   // 1 = thin divider
    [split addSubview:placeholder];

    NSView *bottom = [[NSView alloc] initWithFrame:NSMakeRect(0, frame.size.height - bottomHeight, frame.size.width, bottomHeight)];   // split view is flipped: y grows downwards
    bottom.autoresizesSubviews = YES;
    [split addSubview:bottom];
    NSRect bb = bottom.bounds;

    NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(0, bb.size.height - barHeight, bb.size.width, barHeight)];
    bar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    bar.wantsLayer = YES;
    bar.layer.backgroundColor = [NSColor colorWithWhite:0.22 alpha:1].CGColor;

    CGFloat x = 10;
    NSButton *rewind = [self toolbarButtonWithSymbol:@"backward.end.fill" action:@selector(rewind:)];
    rewind.frame = NSMakeRect(x, 5, 36, 26); x += 40;
    _playButton = [self toolbarButtonWithSymbol:@"play.fill" action:@selector(togglePlay:)];
    _playButton.frame = NSMakeRect(x, 5, 36, 26); x += 48;

    _timeLabel = [NSTextField labelWithString:@"0:00.00"];
    _timeLabel.font = [NSFont monospacedDigitSystemFontOfSize:18 weight:NSFontWeightMedium];
    _timeLabel.textColor = NSColor.whiteColor;
    _timeLabel.frame = NSMakeRect(x, 6, 100, 24); x += 112;

    NSButton *follow = [NSButton checkboxWithTitle:@"Follow" target:self action:@selector(toggleFollow:)];
    follow.state = NSControlStateValueOn;
    follow.frame = NSMakeRect(x, 8, 70, 20); x += 76;
    _followButton = follow;

    NSButton *autoFollow = [NSButton checkboxWithTitle:@"Auto follow" target:self action:@selector(toggleAutoFollow:)];
    autoFollow.state = NSControlStateValueOff;
    autoFollow.toolTip = @"Always start following when playback starts";
    autoFollow.frame = NSMakeRect(x, 8, 100, 20); x += 106;

    NSButton *snap = [NSButton checkboxWithTitle:@"Snap" target:self action:@selector(toggleSnap:)];
    snap.state = NSControlStateValueOn;
    snap.frame = NSMakeRect(x, 8, 60, 20);

    NSTextField *zoomLabel = [NSTextField labelWithString:@"Zoom"];
    zoomLabel.textColor = [NSColor colorWithWhite:1 alpha:0.6];
    zoomLabel.autoresizingMask = NSViewMinXMargin;
    zoomLabel.frame = NSMakeRect(bb.size.width - 230, 8, 40, 18);

    ZoomSlider *zoomSlider = [[ZoomSlider alloc] initWithFrame:NSZeroRect];
    zoomSlider.minValue = log(4.0);
    zoomSlider.maxValue = log(4000.0);
    zoomSlider.doubleValue = log(60.0);
    zoomSlider.target = self;
    zoomSlider.action = @selector(zoomChanged:);
    _zoomSlider = zoomSlider;
    _zoomSlider.autoresizingMask = NSViewMinXMargin;
    _zoomSlider.frame = NSMakeRect(bb.size.width - 185, 8, 170, 20);

    for (NSView *v in @[rewind, _playButton, _timeLabel, follow, autoFollow, snap, zoomLabel, _zoomSlider]) [bar addSubview:v];
    [bottom addSubview:bar];

    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, bb.size.width, timelineHeight)];
    _timeline.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _timeline.followsPlayhead = YES;
    [_timeline addObserver:self forKeyPath:@"following" options:NSKeyValueObservingOptionNew context:NULL];   // scrolling during playback unchecks "Follow"
    _timeline.defaultTrackHeight = trackHeight;
    zoomSlider.timeline = _timeline;
    [_timeline registerClass:[DemoRegionView class] forIdentifier:kRegionIdentifier];
    [_timeline registerClass:[JFWTimelineMarkerView class] forIdentifier:kMarkerIdentifier];
    [_timeline registerClass:[JFWTimelineTrackHeaderView class] forIdentifier:kHeaderIdentifier];
    _timeline.delegate = self;
    [_timeline registerForDraggedTypes:@[ NSPasteboardTypeFileURL ]];   // files dropped from the Finder become regions
    _timeline.dataSource = self;   // triggers the first reloadData
    [bottom addSubview:_timeline];

    _window.contentView = split;

    // Nothing should grab keyboard focus (and draw a focus ring) at launch.
    for (NSView *v in bar.subviews) {
        if ([v isKindOfClass:[NSControl class]]) v.focusRingType = NSFocusRingTypeNone;
    }
    _window.initialFirstResponder = nil;
    [_window makeKeyAndOrderFront:nil];
    [_window makeFirstResponder:nil];
}

#pragma mark NSSplitViewDelegate

- (CGFloat)splitView:(NSSplitView *)sv constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)idx {
    return 100;   // minimum height of the top area
}

- (CGFloat)splitView:(NSSplitView *)sv constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)idx {
    return sv.bounds.size.height - sv.dividerThickness - (36 + 40 + 76);   // bottom keeps bar + ruler + one track
}

- (BOOL)splitView:(NSSplitView *)sv shouldAdjustSizeOfSubview:(NSView *)view {
    return view == sv.subviews.firstObject;   // window resizes change the top area; the timeline keeps its height
}

#pragma mark Transport

- (void)togglePlay:(id)sender {
    _playing = !_playing;
    _timeline.playing = _playing;   // a new playback starts a new follow session
    _playButton.image = [NSImage imageWithSystemSymbolName:_playing ? @"pause.fill" : @"play.fill" accessibilityDescription:nil];
    if (_playing) {
        _lastTick = CACurrentMediaTime();
        _timer = [NSTimer timerWithTimeInterval:1.0 / 60.0 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];   // keeps ticking during drags
    } else {
        [_timer invalidate];
        _timer = nil;
    }
}

- (void)rewind:(id)sender {
    [self seekTo:0];
    [_timeline scrollTimeToVisible:0];
}

- (void)tick:(NSTimer *)timer {
    CFTimeInterval now = CACurrentMediaTime();
    JFWTime t = _time + (now - _lastTick);
    _lastTick = now;
    if (t >= _model.duration + 5) {
        t = _model.duration + 5;
        [self togglePlay:nil];
    }
    [self seekTo:t];
}

- (void)seekTo:(JFWTime)t {
    _time = MAX(0, t);
    _timeline.currentTime = _time;   // the performance-critical call
    long mins = (long)_time / 60;
    double secs = _time - mins * 60;
    _timeLabel.stringValue = [NSString stringWithFormat:@"%ld:%05.2f", mins, secs];
}

- (void)toggleFollow:(NSButton *)sender { _timeline.followsPlayhead = sender.state == NSControlStateValueOn; }
- (void)toggleAutoFollow:(NSButton *)sender { _timeline.autoFollowsPlayhead = sender.state == NSControlStateValueOn; }

/// The "Follow" checkbox shows what the timeline does right now (scrolling away during playback unchecks it, and
/// it is checked again when playback stops if it was enabled before).
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (object == _timeline && [keyPath isEqualToString:@"following"]) {
        _followButton.state = _timeline.following ? NSControlStateValueOn : NSControlStateValueOff;
    } else {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    }
}
- (void)toggleSnap:(NSButton *)sender   { _timeline.snapsToGrid = sender.state == NSControlStateValueOn; }
- (void)zoomChanged:(NSSlider *)sender { _timeline.pixelsPerSecond = exp(sender.doubleValue); }

#pragma mark JFWTimelineViewDataSource

- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv {
    return (NSInteger)_model.tracks.count;
}

- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)track {
    return (NSInteger)_model.tracks[track].regions.count;
}

- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p {
    return _model.tracks[p.track].regions[p.item].range;
}

- (JFWTime)durationOfTimelineView:(JFWTimelineView *)tv {
    return _model.songDuration;
}

// Changing the song length is the client's job: the timeline reports where the user drags the end
// handle, the model decides (here: never shorter than the last region, nor than one second).
- (BOOL)canChangeDurationOfTimelineView:(JFWTimelineView *)tv {
    return YES;
}

- (void)timelineView:(JFWTimelineView *)tv didChangeDuration:(JFWTime)duration {
    _model.songDuration = MAX(duration, MAX(_model.duration, 1));
}

// Resizing is separate from moving: the user may drag the edges of the regions (markers are never resizable). The
// first scrolling track is the example of one whose regions may not be resized.
- (BOOL)timelineView:(JFWTimelineView *)tv canResizeItemAtIndexPath:(NSIndexPath *)p {
    return p.track != [self firstScrollingTrack];
}

// The Master track's region is part of the furniture: it cannot be selected (and so not touched).
- (BOOL)timelineView:(JFWTimelineView *)tv canSelectItemAtIndexPath:(NSIndexPath *)p { return !_model.tracks[p.track].sinks; }

// Drag and drop across the view boundary (moving inside the timeline does not use it): files from the Finder are
// dropped on the scrolling tracks and become four-second regions; regions dragged out leave as their name.
- (NSDragOperation)timelineView:(JFWTimelineView *)tv validateDrop:(id<NSDraggingInfo>)info proposedTrack:(NSInteger *)track proposedTime:(JFWTime *)time {
    DemoTrack *target = _model.tracks[*track];
    const BOOL hasFiles = [info.draggingPasteboard canReadObjectForClasses:@[ NSURL.class ] options:@{ NSPasteboardURLReadingFileURLsOnlyKey: @YES }];
    return (hasFiles && !target.isMarkerLane && !target.sinks) ? NSDragOperationCopy : NSDragOperationNone;
}

- (BOOL)timelineView:(JFWTimelineView *)tv acceptDrop:(id<NSDraggingInfo>)info onTrack:(NSInteger)track atTime:(JFWTime)time {
    NSArray<NSURL *> *files = [info.draggingPasteboard readObjectsForClasses:@[ NSURL.class ] options:@{ NSPasteboardURLReadingFileURLsOnlyKey: @YES }];
    JFWTime start = time;
    for (NSURL *file in files) {
        DemoRegion *region = [[DemoRegion alloc] init];
        region.name = file.lastPathComponent;
        region.range = JFWTimeRangeMake(start, 4);
        region.seed = (NSUInteger)(start * 1000) + 1;
        [_model.tracks[track] insertRegion:region];
        start += 4;
    }
    return files.count > 0;
}

- (id<NSPasteboardWriting>)timelineView:(JFWTimelineView *)tv pasteboardWriterForItemAtIndexPath:(NSIndexPath *)p {
    return _model.tracks[p.track].regions[p.item].name;
}

// Locking: a convenience for "may not move, may not resize", with a lock icon and a darker look. Toggled with the
// Edit menu (Command-L) for the selected regions; the timeline re-reads the item's state when it is reloaded.
- (BOOL)timelineView:(JFWTimelineView *)tv isItemLockedAtIndexPath:(NSIndexPath *)p {
    return _model.tracks[p.track].regions[p.item].locked;
}

- (void)toggleLock:(id)sender {
    NSSet<NSIndexPath *> *selected = _timeline.selectedItemIndexPaths;
    BOOL allLocked = selected.count > 0;
    for (NSIndexPath *p in selected) allLocked = allLocked && _model.tracks[p.track].regions[p.item].locked;
    for (NSIndexPath *p in selected) {
        _model.tracks[p.track].regions[p.item].locked = !allLocked;
        [_timeline reloadItemAtIndexPath:p];
    }
}

// Moving is per region too: the second region of the first scrolling track stays where it is.
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveItemAtIndexPath:(NSIndexPath *)p {
    return !(p.track == [self firstScrollingTrack] && p.item == 1);
}

/// The first track that neither floats nor sinks.
- (NSInteger)firstScrollingTrack {
    NSInteger t = 0;
    while (t < (NSInteger)_model.tracks.count && (_model.tracks[t].isMarkerLane || _model.tracks[t].sinks)) t++;
    return t;
}

- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)range forItemAtIndexPath:(NSIndexPath *)p {
    return [self applyRange:range toRegionAt:p inTrack:p.track];
}

- (NSIndexPath *)timelineView:(JFWTimelineView *)tv moveItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)track timeRange:(JFWTimeRange)range {
    return [self applyRange:range toRegionAt:p inTrack:track];
}

// Option-drag duplicates a region: a copy is inserted, the original stays.
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv duplicateItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)track timeRange:(JFWTimeRange)range {
    DemoRegion *original = _model.tracks[p.track].regions[p.item];
    DemoRegion *copy = [[DemoRegion alloc] init];
    copy.name = [original.name stringByAppendingString:@" copy"];
    copy.seed = original.seed;
    copy.range = range;
    NSInteger idx = [_model.tracks[track] insertRegion:copy];
    return [NSIndexPath indexPathForItem:idx inTrack:track];
}

/// Remove from the source track, update, re-insert sorted into the target track.
- (NSIndexPath *)applyRange:(JFWTimeRange)range toRegionAt:(NSIndexPath *)p inTrack:(NSInteger)target {
    DemoTrack *src = _model.tracks[p.track];
    DemoRegion *region = src.regions[p.item];
    [src.regions removeObjectAtIndex:p.item];
    region.range = range;
    NSInteger idx = [_model.tracks[target] insertRegion:region];
    return [NSIndexPath indexPathForItem:idx inTrack:target];
}

#pragma mark JFWTimelineViewDelegate

- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p {
    DemoTrack *track = _model.tracks[p.track];
    DemoRegion *region = track.regions[p.item];

    if (region.range.duration == 0) {   // a point in time: show a marker
        JFWTimelineMarkerView *marker = [tv makeViewWithIdentifier:kMarkerIdentifier];
        marker.color = track.color;
        return marker;
    }

    DemoRegionView *view = [tv makeViewWithIdentifier:kRegionIdentifier];   // reuse, like NSTableView
    view.title = region.name;
    view.color = track.color;
    view.seed = region.seed;
    return view;
}

- (JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)tv viewForHeaderOfTrack:(NSInteger)track {
    DemoTrack *t = _model.tracks[track];
    JFWTimelineTrackHeaderView *header = [tv makeViewWithIdentifier:kHeaderIdentifier];
    header.title = t.name;
    header.color = t.color;
    return header;
}

- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)track {
    return _model.tracks[track].height;
}

// Pinned tracks: the marker lane stays at the top, the master track at the bottom.
- (BOOL)timelineView:(JFWTimelineView *)tv trackFloats:(NSInteger)track { return _model.tracks[track].isMarkerLane; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackSinks:(NSInteger)track { return _model.tracks[track].sinks; }

// Reordering: drag a track header. The model owns the order; the pinned Markers and Master tracks stay in their strips.
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveTrack:(NSInteger)track { return track > 1; }

- (BOOL)timelineView:(JFWTimelineView *)tv moveTrack:(NSInteger)track toIndex:(NSInteger)index {
    DemoTrack *moved = _model.tracks[track];
    [_model.tracks removeObjectAtIndex:track];
    [_model.tracks insertObject:moved atIndex:index];
    return YES;
}

// Height resizing is the client's job: the timeline reports where the user drags, the model decides.
- (BOOL)timelineView:(JFWTimelineView *)tv canChangeHeightOfTrack:(NSInteger)track {
    return !_model.tracks[track].isMarkerLane;
}

- (void)timelineView:(JFWTimelineView *)tv didChangeHeight:(CGFloat)height ofTrack:(NSInteger)track {
    _model.tracks[track].height = MIN(MAX(height, 40), 240);
}

- (void)timelineView:(JFWTimelineView *)tv requestedScrubTime:(JFWTime)time {
    [self seekTo:time];
    if (_playing) _lastTick = CACurrentMediaTime();
}

- (void)timelineView:(JFWTimelineView *)tv didRequestDeleteItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    // Delete from the highest index down so earlier indices stay valid.
    NSArray *sorted = [paths sortedArrayUsingComparator:^NSComparisonResult(NSIndexPath *a, NSIndexPath *b) {
        if (a.track != b.track) return a.track < b.track ? NSOrderedDescending : NSOrderedAscending;
        if (a.item == b.item) return NSOrderedSame;
        return a.item < b.item ? NSOrderedDescending : NSOrderedAscending;
    }];
    for (NSIndexPath *p in sorted) [_model.tracks[p.track].regions removeObjectAtIndex:p.item];
    [tv deselectAll];
    [tv reloadData];
}

@end

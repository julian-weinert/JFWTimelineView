# JFWTimelineView

A timeline control for AppKit (Objective-C, ARC, macOS 12+): a ruler with a draggable playhead, any number of tracks
holding regions or point markers, a track header column, and the editing behaviour of a DAW arrange view.

- Data source and delegate protocols, like `NSTableView`; the client owns the model and every change is a request
  (ignoring a callback means no change).
- Regions (with a time range) and markers (zero duration), views that are created and reused on demand, so thousands
  of items stay cheap.
- Move and resize items, move them between tracks, snapping to the grid, the playhead and other items, selection
  with a rubber band, zooming and following the playhead.
- Track headers (resizable column and track heights, reordering by dragging a header), floating and sinking tracks
  that stay pinned to the top or bottom, and an end marker the user can drag to change the duration.

The API is documented in the header comments: start with
[`JFWTimelineView.h`](Sources/JFWTimelineView/include/JFWTimelineView.h).

## Using it

**Swift Package Manager.** Add the package (this directory, or its repository) as a dependency and link the
`JFWTimelineView` product. In Objective-C `@import JFWTimelineView;` (or `#import "JFWTimelineView.h"`), in Swift `import JFWTimelineView`.
(The headers are flat in `include/`, so the framework-style `<JFWTimelineView/JFWTimelineView.h>` does not resolve.)

**Copying the sources.** Add the contents of `Sources/JFWTimelineView/` (headers from `include/` and the `.m` files) to
an app target, with ARC on. From a Swift app use a bridging header with `#import "JFWTimelineView.h"`.

A minimal marker-only timeline:

```objc
JFWTimelineView *timeline = [[JFWTimelineView alloc] initWithFrame:frame];
[timeline registerClass:[JFWTimelineMarkerView class] forIdentifier:@"marker"];
timeline.dataSource = self;   // number of tracks and items, time range of each item (duration 0 = marker)
timeline.delegate = self;     // the views: [tv makeViewWithIdentifier:@"marker"]
[timeline reloadData];
timeline.currentTime = 2.5;   // the playhead
```

Optional data source and delegate methods switch features on: `setTimeRange:forItemAtIndexPath:` to move items,
`canMoveTrack:` + `moveTrack:toIndex:` to reorder tracks, `viewForHeaderOfTrack:` for the header column,
`trackFloats:` / `trackSinks:` to pin tracks, `canChangeDurationOfTimelineView:` for the end marker. Without them the
feature is off.

## Layout

```
Package.swift
Sources/JFWTimelineView/        the library
    include/                    public headers (JFWTimelineView.h is the umbrella header)
    *.m, *+Internal.h, ...      implementation and private headers
Tests/JFWTimelineViewTests/     XCTest unit tests (no host app)
Examples/JFWTimelineDemo/       a demo app (Xcode project) with transport controls
test.sh                         runs the tests
```

## Tests and demo

```bash
./test.sh                                  # swift test; add --filter SomeTests to narrow it
open Package.swift                         # or open the package in Xcode: ⌘U runs the tests
open Examples/JFWTimelineDemo/JFWTimelineDemo.xcodeproj    # the demo app
```

The demo project compiles the library sources straight from `Sources/JFWTimelineView`.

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

Add the contents of `Sources/JFWTimelineView/` (the headers in `include/` and all `.m` files) to your app target, with
ARC on, and `#import "JFWTimelineView.h"`. From a Swift app use a bridging header with the same import.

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
Sources/JFWTimelineView/        the library
    include/                    public headers (JFWTimelineView.h imports the others)
    *.m, *+Internal.h, ...      implementation and private headers
Tests/JFWTimelineViewTests/     XCTest unit tests (no host app)
Examples/JFWTimelineDemo/       a demo app with transport controls
JFWTimelineView.xcodeproj       the demo app and the unit tests
test.sh                         runs the tests
```

## Documentation

The public headers are documented with Doxygen-style comments (`@brief`, `@param`, `@return`, ...), which Xcode
shows in Quick Help and code completion and which Doxygen can turn into HTML. They are checked with `-Wdocumentation`
(on in the project).

## Tests and demo

```bash
./test.sh        # runs the unit tests; pass -only-testing:JFWTimelineViewTests/SomeTests to narrow it
```

Open `JFWTimelineView.xcodeproj` in Xcode to run the demo app (scheme `JFWTimelineDemo`) or the tests (⌘U, scheme
`JFWTimelineViewTests`).

## License

[WTFPL](LICENSE), version 2: do what the fuck you want to.

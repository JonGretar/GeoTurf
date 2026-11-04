# Point/Polygon compatibility fixtures

Geometry and properties copied without semantic changes (JSON whitespace
compacted) from TurfJS **v7.2.0**, commit
`7b0f0374c4668cd569f8904c71e2ae7d941be867` (MIT license; see the
[upstream license notice retained here](LICENSE)).
Upstream paths below are relative to `packages/`.

| Local file | Upstream path | Upstream expectation |
| --- | --- | --- |
| `inside.geojson` | `turf-boolean-contains/test/true/Point/Polygon/PointInsidePolygonBoundary.geojson` | Contains true |
| `boundary.geojson` | `turf-boolean-contains/test/false/Point/Polygon/PointOnPolygonBoundary.geojson` | Contains false |
| `outside.geojson` | `turf-boolean-contains/test/false/Point/Polygon/PointIsNotContainedByPolygon.geojson` | Contains false |
| `hole-boundary.geojson` | `turf-boolean-touches/test/true/Point/Polygon/PointOnHole.geojson` | Touches true |

Source:
<https://github.com/Turfjs/turf/tree/7b0f0374c4668cd569f8904c71e2ae7d941be867/packages>

Inspected `index.ts` and `test.ts` for boolean-contains, boolean-within,
boolean-intersects, boolean-disjoint and boolean-touches at this pin.
Contains/within use strict point-in-polygon; disjoint negates inclusive
point-in-polygon; intersects negates disjoint; touches checks each ring's edges.
The upstream tests load true/false fixture directories, with optional external
Shapely/JSTS comparisons. Those external comparisons were not run here.

GeoTurf tests replay these four geometries through all five predicates in the
approved argument orders. Only the upstream expectations in the table are
fixture parity evidence; the additional truth-table expectations follow the
independently specified topology contract, not an executed TurfJS oracle.
No TurfJS runtime or full upstream suite was executed.

Intentional differences: GeoTurf supports only Point/Polygon pairs, uses
`ArgumentError`, validates WGS84 SRIDs, defines empty polygons explicitly,
accepts open rings, and rejects cheaply detectable invalid rings. TurfJS's
broader geometry support, options and incidental invalid-input behavior are
not compatibility promises.

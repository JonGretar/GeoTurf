# Point–polygon relationships

State: `Done`
Priority: `P1`
Owner: `Implementation thread commissioned by JonGretar`
Dependencies: Existing classification contracts in `lib/geo/turf/classification.ex`
and `test/geo/turf/classification_test.exs`.

## Outcome

Callers can distinguish a point inside, on, or outside a Polygon through
`contains?/2`, `within?/2`, `intersects?/2`, `disjoint?/2`, and `touches?/2`
in `Geo.Turf.Classification`. This is the first bounded slice of the existing
[boolean relationships roadmap outcome](../../ROADMAP.md#now-spatial-fundamentals),
not a commitment to finish all geometry combinations in this change.

## Current Support Audit

Source audit of `lib/geo/turf/classification.ex` and its classification tests:

| Existing operation | Accepted combinations | Contract and evidence |
| --- | --- | --- |
| `point_in_polygon?/3` | Point → Polygon or MultiPolygon | Boundary included by default; `ignore_boundary: true` excludes it. Tests cover concavity, holes, multipart polygons, boundary examples, regression and empty polygons. |
| `points_within_polygon/2` | List of Points → Polygon or MultiPolygon | Filters through boundary-inclusive point-in-polygon. Despite its name, this is not the proposed strict topological `within?`. Fixture tests cover Polygon and MultiPolygon. |
| `point_on_line?/3` | Point → LineString or MultiLineString | Geodesic distance, inclusive endpoints and non-negative tolerance in length units; empty lines false. Tests cover endpoints, tolerance and a zero-length-line regression. |
| `nearest_point/3`, `nearest_point_on_line/3` | Point → point list, or Point → line/multiline | Nearest queries, not general relationship predicates. Snapping tests include empty and degenerate paths and independent multipart members. |
| Six roadmap predicates | None | No public contains, within, intersects, disjoint, crosses or touches implementation found. |

Existing public operations validate WGS84 SRIDs. Polygon membership uses
planar ray casting, with exact floating-point cross-product boundary checks;
line membership uses spherical great-circle calculations. They cannot be
silently combined into one uniform topology engine.

The polygon helper implicitly closes open rings and strips one closing
coordinate. Its zero-length segment check can classify any point as on a
duplicate consecutive vertex's segment (both dot products become zero).
Tiny rings and empty holes lack intentional contracts. These are audit risks,
not claims of newly executed regressions. Some boundary test labels also
misdescribe their coordinates; new tests must identify actual hole edges and
vertices explicitly rather than copying labels.

## Recommended Support Matrix

P = Point, L = LineString, A = Polygon. An arrow specifies argument order;
`↔` means both orders. “Later” is a recommendation for separate approved
plans, not scope scheduled by this plan. Unsupported is not the same as false.

| Predicate | Initial slice | Later simple geometry coverage | Deferred multipart/collections |
| --- | --- | --- | --- |
| `contains?` | A → P | All nine ordered pairs of P, L, A | All MultiPoint, MultiLineString, MultiPolygon and GeometryCollection pairs |
| `within?` | P → A | Reverse of every supported contains pair | Same |
| `intersects?` | P ↔ A | All nine ordered pairs of P, L, A | Same |
| `disjoint?` | P ↔ A | Same as intersects, exact complement | Same |
| `touches?` | P ↔ A | All nine ordered pairs; P/P always false | Same |
| `crosses?` | No public function in this slice | L/L and L ↔ A; single P against P/L/A and A/A are defined false once supported | MultiPoint can cross a line/area when some points are inside and some outside; requires whole-geometry rules |

For later contains/within, dimensionally impossible pairs have a defined false
result, not an exception, once that pair is supported. Equal non-empty geometries
contain themselves. Do not generalize polygon containment by checking only
vertices: an edge can leave a concave polygon or pass through a hole.

Suggested later order: simple point/line relationships, line/line, line/polygon,
polygon/polygon, then multipart topology. Each needs a new bounded plan.
Multipart contains is not generally “one member contains the other”; multipart
touches and crosses cannot generally be computed with `Enum.any?`. Shared
component boundaries require whole-geometry treatment.

## Proposed Semantics

For a non-empty valid Polygon A and Point P:

| Point location | contains(A,P) / within(P,A) | intersects in either order | disjoint in either order | touches in either order |
| --- | --- | --- | --- | --- |
| Interior | true | true | false | false |
| Outer or hole boundary | false | true | false | true |
| Exterior, including hole interior | false | false | true | false |

“Contains” requires some shared interior, not just shared boundary. For a point
this excludes the boundary; for later line/polygon containment it does **not**
mean every point must strictly avoid the boundary. Intersects means any shared
point. Disjoint is its negation for supported, valid inputs. Touches means
shared points but no shared interior. Crosses is not a synonym for intersects:
two lines sharing an endpoint touch, while lines meeting through their
interiors can cross; overlapping collinear lines do not cross.

Recommended new-function input contracts, approved by JonGretar:

- Two-dimensional finite numeric `{longitude, latitude}` coordinates only.
  No altitude, projection, rounding, snapping, units or tolerance options.
  Decimal floating-point calculations are not exact arithmetic; near-edge
  results can be sensitive to representation. Do not advertise robust topology.
- Accept SRID `4326` and `nil` (caller asserts WGS84); reject other declared
  SRIDs with `ArgumentError`. Validate both inputs before empty short-circuits.
- Use straight edges in longitude/latitude space, not shortest paths on a globe.
  No automatic longitude wrapping, antimeridian cutting or polar interpretation.
  Callers must supply appropriately cut geometries; MultiPolygon support is
  deferred. This differs intentionally from existing geodesic `point_on_line?`.
- Polygon `[]` or `[[]]` is empty: contains, within, intersects and touches false;
  disjoint true. A Point without a numeric coordinate pair is invalid, not an
  empty point representation. Reject it with `ArgumentError`.
- Accept either winding and implicitly close open non-empty rings, preserving
  the existing point-in-polygon convenience. Ignore consecutive duplicate
  coordinates for location calculations; never treat a zero-length segment as
  containing every point.
- Reject non-empty rings with fewer than three distinct vertices, zero signed
  area, malformed coordinate tuples, and empty hole rings with `ArgumentError`
  in the new functions. Self-intersecting rings, holes outside shells, and
  overlapping holes are invalid input with no promised result; full validity
  detection or repair is not part of this slice. Cheap checks do not prove
  topological validity.
- Unsupported geometry types or argument orders raise `ArgumentError` with
  supported pairs in the message; never return false as a fallback.

Existing `point_in_polygon?` and `points_within_polygon` defaults must not change.
If a shared locator requires a duplicate-vertex correctness fix, add a focused
regression and disclose it under Fixed. Do not silently impose the new
validation rules on existing APIs; investigate a separate compatibility change
if it cannot be isolated.

## Algorithm And Alternatives

**Recommend one private three-way point locator** (`inside`, `boundary`,
`outside`) with thin predicate dispatch. Walk each ring's edges: first check
whether the point lies on an edge; otherwise count horizontal ray crossings.
An odd crossing count means inside the shell; being inside a hole means outside
the polygon. This is a linear scan in the number of ring vertices, easy to
explain and independently test. Reuse the existing approach rather than write
five independent algorithms. A bounded refactor should preserve existing tests.
Use a linear traversal rather than repeated linked-list indexing if rewriting
the ring loop; no standalone optimization project is required.

Alternatives:

1. Only contains/within wrappers: smallest API addition, but leaves callers
   without a boundary distinction and risks duplicating membership logic later.
   Five predicates over one point locator are still one coherent small slice.
2. Start with line/line crossing: useful for roads, but requires robust segment
   intersections, collinear overlap and endpoint topology, and first settling
   planar versus geodesic semantics. Defer rather than expand this slice.
3. Add GEOS or a complete DE-9IM engine now: strong long-term generality, but
   native packaging or a substantial topology engine is disproportionate to this
   hobby-project slice. Reconsider before polygon/polygon work.
4. Add an epsilon to hide floating-point errors: easy but scale-dependent and
   can make complementary predicates disagree. Prefer a documented no-tolerance
   model now; robust orientation arithmetic requires its own justified scope.

## References And Compatibility Evidence

Algorithm reference:
[Franklin's PNPOLY](https://wrfranklin.org/Research/Short_Notes/pnpoly.html)
explains horizontal-ray parity and the careful inequalities that avoid counting
a ray-through-vertex twice. Our separate segment check identifies boundaries
before parity is applied. A zero-length edge contains only its one endpoint:
the old dot-product range became `0 <= 0 <= 0` for every point, causing the bug.
No epsilon is added; a tolerance would change the topology rather than repair
that algebraic mistake.

Independent semantics evidence:

- [PostGIS ST_Contains](https://postgis.net/docs/ST_Contains.html) explains the
  OGC Simple Features interior requirement and inverse relationship with within.
- [PostGIS ST_Touches](https://postgis.net/docs/ST_Touches.html) defines boundary
  contact without shared interior.
- [PostGIS ST_Crosses](https://postgis.net/docs/ST_Crosses.html) distinguishes
  dimensions, overlap and crossing, including the GEOS symmetric extension.
- [RFC 7946 §3.1.1 and §3.1.9](https://datatracker.ietf.org/doc/html/rfc7946#section-3.1.1)
  distinguishes straight coordinate-space edges from geodesics and recommends
  cutting antimeridian crossings. It specifies representation, not predicate truth.

These references support the contract; they do not certify this implementation.
Hand-derived truth tables for squares, holes and triangles provide independent
expected results. Record coordinates and a short reason for every expected answer.
For later difficult topology, compare against version-recorded GEOS/PostGIS
geometry results, not geography results; no runtime dependency is proposed.

TurfJS is a compatibility target, not the correctness oracle. The documented
`temp/TurfJS/` source was absent in this worktree during planning. Implementation
must pin an upstream commit/version, inspect the relevant contains/within,
intersects/disjoint and touches source/tests, and import only applicable
Point/Polygon fixtures with provenance. Record intentional deviations (limited
pair support, errors, empties, open rings and invalid inputs). Do not claim parity
based solely on the existing point-in-polygon fixture subset. No upstream parity
execution or GEOS differential test was performed during planning.

Implementation pinned TurfJS v7.2.0 at
`7b0f0374c4668cd569f8904c71e2ae7d941be867`, inspected the five modules and
their tests, and imported four applicable fixtures. See
[`relationships/README.md`](../../../priv/fixtures/relationships/README.md) for
provenance, evidence boundaries and deliberate deviations.

## Non-goals

- `crosses?`, other geometry pairs, multipart or Feature support.
- Geometry hygiene, polygon set operations, spatial indexes or bulk querying.
- General validity checking/repair, a new native dependency or robust topology engine.
- Changing the existing geodesic line contract or existing boundary-inclusive APIs.
- A release, version bump, publication or implementation in the planning thread.

## Checklist

- [x] Obtain explicit approval for scope and the input/compatibility choices below.
- [x] Pin TurfJS references and add failing focused acceptance tests first (TDD).
- [x] Add the smallest shared point locator and supported predicate dispatch.
- [x] Preserve legacy behavior except an explicitly tested duplicate-edge bug fix.
- [x] Add doctests, support/error/precision documentation and Unreleased changelog entries.
- [x] Run every verification command, record results, and request review.

## Acceptance Criteria

- [x] Exactly the initial matrix is public and tested, including rejected reverse
  contains/within orders and unsupported MultiPolygon/line/collection pairs.
- [x] All rows of the location truth table pass in both symmetric argument orders,
  including actual hole edge midpoints, hole vertices and shell vertices.
- [x] Concavity, multiple holes, reversed winding, open/closed rings and duplicate
  consecutive vertices have explicit expected outcomes.
- [x] Empty polygons, malformed points, degenerate rings and empty holes obey the
  proposed error/empty rules; invalid SRIDs raise even with an empty counterpart.
- [x] Near-edge samples on each side, sloping edges and horizontal ray-through-vertex
  cases exercise floating-point and crossing-count limits without rounding inputs.
- [x] Contains/within inversion, intersects/disjoint complement and touches symmetry
  hold across a deterministic case table; touches implies intersects and not within.
- [x] Applicable pinned TurfJS fixtures and independent hand-derived cases pass;
  deviations and fixture provenance are documented.
- [x] Existing classification tests remain green, including MultiPolygon and
  geodesic line behavior; no new runtime dependency is introduced.
- [x] Public docs explicitly distinguish strict within from the legacy list filter,
  planar topology from geodesic distance, unsupported inputs from false results,
  and cheap validation from full geometry validity.

## Verification

Run these exact commands during implementation:

```sh
mix test test/geo/turf/classification_test.exs
mix test
mix precommit
mix docs --warnings-as-errors
```

Keep new predicate tests in the existing classification test file so the focused
command covers them. `mix precommit` includes compilation with warnings as errors,
format checking, all tests, Dialyzer and strict Credo. Record tool/runtime failures
as failures to verify, not passes. No TDD exception is proposed.

## Decisions Requiring User Input

All three scope decisions below were approved in the implementation commission.
No further scope decision is required. JonGretar subsequently authorized landing
through `/land-geoturf-changes`.

1. Approve five predicates for Point/Polygon only, leaving crosses and MultiPolygon
   for later? Recommendation: yes; avoid promising a general geometry engine.
2. Approve planar, no-tolerance topology even though `point_on_line?` is geodesic?
   Recommendation: yes, with prominent documentation; never silently reuse it.
3. Approve the proposed empty/error policy and stricter validation only for new
   functions? Recommendation: yes; preserve legacy defaults and disclose any fix.

## Decision Log

- 2026-11-04: Planning-only audit recommends a point/polygon vertical slice.
  All recommendations remained Proposed pending scope approval.
- Implementation commissioning: JonGretar approved all three decisions above.
  Retrieved the complete 259-line proposal from planning thread
  `ksQQKqQJKYKcTwqp2gRGSdAiepLOABPZ15IBxBDPAjSg2phC2ofOERzwkR86`;
  materialized it here with approval/state and handoff updates. No linked ADR.
  Implementation and verification were authorized separately from landing.
- 2026-11-04: JonGretar invoked `/land-geoturf-changes`, authorizing direct
  non-force landing on `origin/main`, including the two review fixes. No release
  or publication is authorized.

## Handoff

Review follow-up complete in the review fork: retained TurfJS's upstream MIT
notice beside the fixtures and corrected the provenance link. Added a regression
for improper ring and coordinate list tails in every supported argument order.
The focused test failed with `FunctionClauseError` before the fix; validation now
walks list tails explicitly and raises the documented `ArgumentError`. Legacy
APIs are unchanged. These follow-up changes were pulled into the implementation
thread and are included in the landing scope.

Implemented and verified, including review fixes. Landing authorized and being
verified through the landing workflow; final commit and exact-SHA CI evidence
will be reported in the landing thread. No release, version bump or publication.
Review requested through the commissioning hub; no additional agents delegated.

Files touched: classification implementation/tests, four relationship fixtures
and their provenance README, public README, Unreleased changelog, roadmap link,
this plan and its index. One private polygon locator serves legacy membership
and the five new predicates; strict validation is confined to the new APIs.
The ring walk is linear. Nonzero signed area necessarily requires at least
three distinct vertices, so no separate coordinate deduplication/rounding is
needed. Signed area is translated to the first vertex to reduce cancellation.
Consecutive duplicate edges have only their endpoint as boundary, not the
entire plane.

TDD evidence: before implementation the focused command failed nine tests:
eight for missing predicates and one demonstrating the reported duplicate-edge
false boundary match. After implementation it passed. Added a further explicit
legacy degenerate-ring compatibility test and rejected Polygon/Polygon cases.
Final checks on Elixir 1.20.4 / OTP 28 (ERTS 16.1.1):

| Exact command | Result |
| --- | --- |
| `mix test test/geo/turf/classification_test.exs` | Pass after review fixes: 59 (7 doctests, 52 tests) |
| `mix test` | Pass after review fixes: 137 (32 doctests, 105 tests) |
| `mix precommit` | Pass after review fixes: compile, format, 137 tests, Dialyzer 0 errors, strict Credo no issues |
| `mix docs --warnings-as-errors` | Pass: HTML, Markdown and EPUB generated |

Also ran `mix format` and `git diff --check` successfully. Initial dependency
compilation/PLT creation emitted third-party warnings; final project checks
passed. No minimum-runtime matrix, GitHub CI, executed TurfJS suite or
GEOS/PostGIS differential test was run. Fixture replay is the bounded parity
evidence; independently derived square/hole/concavity/triangle truth tables
and Franklin's algorithm explanation support correctness separately.

Single next action: finish the authorized landing workflow, requiring local
precommit success and passing GitHub CI for the exact commit on `origin/main`.

## Release Preparation — 2026-11-04

The feature landed on `origin/main` at
`9611e142ea61d1137363a88b5b5c3799d162d6d9`.
[Exact-commit CI](https://github.com/JonGretar/GeoTurf/actions/runs/41909137790)
passed compilation/tests on Elixir 1.15.6 / OTP 26.2 and Elixir 1.18.4 /
OTP 28.0.2, plus formatting, strict Credo, documentation and Dialyzer.
This supersedes the pending landing action above; the historical local
verification record remains unchanged.

Release preparation proposes `0.7.0`, dated 2026-11-04, for the five new
Point/Polygon predicates and the legacy duplicate-vertex boundary fix.
The latest origin tag, GitHub release and Hex package version are `0.6.0`.
The changelog retains the complete Unreleased feature/fix entries under the
proposed version, and `mix.exs` uses the same version. No library code changed.

This is a feature release, not completion of the broader `0.7` direction in
`docs/V1.md`: other boolean geometry pairs, `crosses?` and geometry hygiene
remain deferred. The roadmap stays open. Keep this Done plan in the active
directory until the associated milestone release actually occurs; preparation
alone does not meet the workflow's post-release archival condition.

Release-candidate checks passed locally on Elixir 1.20.4 / OTP 28.1.1:

| Exact command | Result |
| --- | --- |
| `mix test test/geo/turf/classification_test.exs` | 59 passed (7 doctests, 52 tests) |
| `mix test` | 137 passed (32 doctests, 105 tests) |
| `mix precommit` | Compile, format, 137 tests, Dialyzer (0 errors), strict Credo passed |
| `mix docs --warnings-as-errors` | HTML, Markdown and EPUB generated |
| `mix hex.build` | Local `geo_turf-0.7.0.tar` built with expected package files and dependency |
| `git diff --check` | Passed |

Dependency compilation and PLT creation emitted third-party warnings; project
checks passed. The package build is local only, not publication. The supported
runtime matrix was verified in the landed feature CI above, not rerun locally
for this metadata-only candidate. Candidate exact-SHA CI has not run because
no candidate commit has been pushed. No executed TurfJS or GEOS differential
suite was run during preparation.

JonGretar subsequently approved `0.7.0` and all proposed external actions:
landing the reviewed release changes, creating/pushing `v0.7.0`, publishing
the Hex package/docs and creating a GitHub release. Publication is not yet
complete. Single next action: land the verified release commit, require its
exact-SHA CI to pass, then tag and publish. Archive/update plan links only
after release.

## Release Outcome — 2026-11-04

Released in `0.7.0`. The release commit
`d964039f8d3061368302582ac5b9ad69b58d143c` landed on `origin/main`;
[all exact-SHA CI jobs passed](https://github.com/JonGretar/GeoTurf/actions/runs/41910757399).
Local `mix precommit`, `mix docs --warnings-as-errors` and `git diff --check`
also passed immediately before landing.

The remote `v0.7.0` tag points to that commit.
[Hex package](https://hex.pm/packages/geo_turf/0.7.0),
[versioned docs](https://geo-turf.hexdocs.pm/0.7.0/) and
[GitHub release](https://github.com/JonGretar/GeoTurf/releases/tag/v0.7.0)
were published with JonGretar's explicit approval. Hex confirmed `has_docs: true`
and package checksum
`7a7eb69495b61e87b68a647d5f72168bde515951a8acd6bf9503451605f832b6`.

Archived this Done plan after publication and updated its relative links,
the plan index and roadmap link. No remaining release action for this slice.
The wider boolean/hygiene roadmap remains open.

defmodule Geo.Turf.ClassificationTest do
  use ExUnit.Case
  use Fixate.Case
  alias Geo.Turf.Classification, as: C
  doctest Geo.Turf.Classification

  describe "Point/Polygon relationships" do
    @shell [{0, 0}, {10, 0}, {10, 10}, {0, 10}, {0, 0}]
    @hole [{2, 2}, {4, 2}, {4, 4}, {2, 4}, {2, 2}]
    @second_hole [{6, 6}, {8, 6}, {8, 8}, {6, 8}, {6, 6}]

    test "hand-derived square and hole truth table, independent of TurfJS" do
      polygon = %Geo.Polygon{coordinates: [@shell, @hole, @second_hole]}

      # Interior, exterior, shell edge/vertex, hole edge/vertex, hole interiors.
      for {coordinate, location} <- [
            {{1, 1}, :inside},
            {{11, 5}, :outside},
            {{0, 5}, :boundary},
            {{0, 0}, :boundary},
            {{3, 2}, :boundary},
            {{2, 2}, :boundary},
            {{3, 3}, :outside},
            {{7, 7}, :outside},
            {{7, 6}, :boundary},
            {{5, 5}, :inside},
            {{-1.0e-12, 5}, :outside},
            {{1.0e-12, 5}, :inside}
          ] do
        assert_relationships(polygon, %Geo.Point{coordinates: coordinate}, location)
      end
    end

    test "winding, implicit closure and consecutive duplicates do not change location" do
      for shell <- [@shell, Enum.reverse(@shell), Enum.drop(@shell, -1), [{0, 0} | @shell]],
          hole <- [@hole, Enum.reverse(@hole), Enum.drop(@hole, -1), [{2, 2} | @hole]] do
        polygon = %Geo.Polygon{coordinates: [shell, hole]}
        assert_relationships(polygon, %Geo.Point{coordinates: {1, 1}}, :inside)
        assert_relationships(polygon, %Geo.Point{coordinates: {3, 3}}, :outside)
        assert_relationships(polygon, %Geo.Point{coordinates: {3, 2}}, :boundary)
        assert_relationships(polygon, %Geo.Point{coordinates: {12, 12}}, :outside)
      end
    end

    test "concavity and horizontal ray through vertices" do
      # The notch removes the upper-right square. y=2 passes through two vertices.
      polygon = %Geo.Polygon{coordinates: [[{0, 0}, {4, 0}, {4, 2}, {2, 2}, {2, 4}, {0, 4}]]}

      for {coordinate, location} <- [
            {{1, 2}, :inside},
            {{3, 3}, :outside},
            {{3, 2}, :boundary},
            {{5, 2}, :outside},
            {{2, 2}, :boundary}
          ] do
        assert_relationships(polygon, %Geo.Point{coordinates: coordinate}, location)
      end
    end

    test "sloping edge has no tolerance or rounding" do
      triangle = %Geo.Polygon{coordinates: [[{0, 0}, {4, 0}, {0, 4}]]}

      for {coordinate, location} <- [
            {{2, 2}, :boundary},
            {{2, 2 - 1.0e-12}, :inside},
            {{2, 2 + 1.0e-12}, :outside},
            {{-1, 4}, :outside}
          ] do
        assert_relationships(triangle, %Geo.Point{coordinates: coordinate}, location)
      end
    end

    test "empty polygons are disjoint but still validate the point and both SRIDs" do
      for rings <- [[], [[]]] do
        polygon = %Geo.Polygon{coordinates: rings}
        point = %Geo.Point{coordinates: {1, 1}, srid: 4326}
        assert_relationships(polygon, point, :outside)

        for predicate <- [:contains?, :within?, :intersects?, :disjoint?, :touches?] do
          for {p, a} <- [
                {%{point | srid: 3857}, polygon},
                {point, %{polygon | srid: 3857}},
                {%{point | coordinates: nil}, polygon}
              ] do
            args = if predicate == :contains?, do: [a, p], else: [p, a]
            assert_raise ArgumentError, fn -> apply(C, predicate, args) end
          end
        end
      end
    end

    test "new validation rejects malformed coordinates, degenerate rings and empty holes" do
      point = %Geo.Point{coordinates: {1, 1}}

      for rings <- [
            nil,
            [nil],
            [[{0, 0}]],
            [[{0, 0}, {1, 1}]],
            [[{0, 0}, {1, 1}, {2, 2}]],
            [[{0, 0}, {1, 1}, {0, 0}, {1, 1}]],
            [[{0, 0}, {1, 0}, {0, "bad"}]],
            [@shell, []],
            [[], @hole],
            [@shell, [{1, 1}, {2, 2}]]
          ],
          predicate <- [:contains?, :within?, :intersects?, :disjoint?, :touches?] do
        polygon = %Geo.Polygon{coordinates: rings}
        args = if predicate == :contains?, do: [polygon, point], else: [point, polygon]
        assert_raise ArgumentError, fn -> apply(C, predicate, args) end
      end

      for coordinate <- [nil, [], {1}, {1, 2, 3}, {"1", 2}],
          predicate <- [:contains?, :within?, :intersects?, :disjoint?, :touches?] do
        polygon = %Geo.Polygon{coordinates: [@shell]}
        point = %Geo.Point{coordinates: coordinate}
        args = if predicate == :contains?, do: [polygon, point], else: [point, polygon]
        assert_raise ArgumentError, fn -> apply(C, predicate, args) end
      end
    end

    test "improper ring and coordinate lists raise ArgumentError in every supported order" do
      point = %Geo.Point{coordinates: {1, 1}}

      for rings <- [[@shell | :invalid], [[{0, 0}, {4, 0}, {0, 4} | :invalid]]] do
        polygon = %Geo.Polygon{coordinates: rings}

        assert_raise ArgumentError, fn -> C.contains?(polygon, point) end
        assert_raise ArgumentError, fn -> C.within?(point, polygon) end

        for predicate <- [:intersects?, :disjoint?, :touches?],
            args <- [[point, polygon], [polygon, point]] do
          assert_raise ArgumentError, fn -> apply(C, predicate, args) end
        end
      end
    end

    test "only the approved ordered pairs are supported" do
      point = %Geo.Point{coordinates: {1, 1}}
      polygon = %Geo.Polygon{coordinates: [@shell]}
      assert_raise ArgumentError, ~r/Polygon.*Point/, fn -> C.contains?(point, polygon) end
      assert_raise ArgumentError, ~r/Point.*Polygon/, fn -> C.within?(polygon, point) end

      for predicate <- [:contains?, :within?, :intersects?, :disjoint?, :touches?] do
        assert_raise ArgumentError, fn -> apply(C, predicate, [polygon, polygon]) end
      end

      for unsupported <- [
            point,
            %Geo.LineString{},
            %Geo.MultiPoint{},
            %Geo.MultiPolygon{},
            %Geo.MultiLineString{},
            %Geo.GeometryCollection{},
            nil
          ],
          predicate <- [:contains?, :within?, :intersects?, :disjoint?, :touches?] do
        assert_raise ArgumentError, fn -> apply(C, predicate, [point, unsupported]) end
        assert_raise ArgumentError, fn -> apply(C, predicate, [unsupported, point]) end
      end
    end

    test "pinned TurfJS fixture subset" do
      for {name, location} <- [
            {"inside", :inside},
            {"boundary", :boundary},
            {"outside", :outside},
            {"hole-boundary", :boundary}
          ] do
        geometries =
          "priv/fixtures/relationships/#{name}.geojson"
          |> File.read!()
          |> FixtureParser.parse_geojson()

        polygon = Enum.find(geometries, &match?(%Geo.Polygon{}, &1))
        point = Enum.find(geometries, &match?(%Geo.Point{}, &1))
        assert_relationships(polygon, point, location)
      end
    end
  end

  test "duplicate vertices do not turn every point into a legacy boundary match" do
    polygon = %Geo.Polygon{coordinates: [[{0, 0}, {0, 0}, {4, 0}, {4, 4}, {0, 4}, {0, 0}]]}
    outside = %Geo.Point{coordinates: {9, 9}}
    inside = %Geo.Point{coordinates: {2, 2}}
    boundary = %Geo.Point{coordinates: {0, 0}}
    refute C.point_in_polygon?(outside, polygon)
    assert C.point_in_polygon?(inside, polygon, ignore_boundary: true)
    assert C.point_in_polygon?(boundary, polygon)
    refute C.point_in_polygon?(boundary, polygon, ignore_boundary: true)
    assert C.points_within_polygon([outside, inside, boundary], polygon) == [inside, boundary]
    refute C.point_in_polygon?(outside, %Geo.MultiPolygon{coordinates: [polygon.coordinates]})
  end

  test "new ring validation is not imposed on legacy membership" do
    segment_ring = %Geo.Polygon{coordinates: [[{0, 0}, {2, 0}, {0, 0}]]}
    point = %Geo.Point{coordinates: {1, 0}}
    assert C.point_in_polygon?(point, segment_ring)
    assert_raise ArgumentError, fn -> C.intersects?(point, segment_ring) end
  end

  defp assert_relationships(polygon, point, location) do
    inside = location == :inside
    boundary = location == :boundary
    intersects = location != :outside
    assert C.contains?(polygon, point) == inside
    assert C.within?(point, polygon) == inside

    for {a, b} <- [{polygon, point}, {point, polygon}] do
      assert C.intersects?(a, b) == intersects
      assert C.disjoint?(a, b) == not intersects
      assert C.touches?(a, b) == boundary
    end
  end

  # ---------------------------------------------------------------------------
  # point_in_polygon? — simple and concave polygons
  # Mirrors: TurfJS "boolean-point-in-polygon -- featureCollection"
  # ---------------------------------------------------------------------------

  @simple_poly %Geo.Polygon{
    coordinates: [
      [{0, 0}, {0, 100}, {100, 100}, {100, 0}, {0, 0}]
    ]
  }
  @concave_poly %Geo.Polygon{
    coordinates: [
      [{0, 0}, {50, 50}, {0, 100}, {100, 100}, {100, 0}, {0, 0}]
    ]
  }

  test "point inside simple polygon" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {50, 50}}, @simple_poly) == true
  end

  test "point outside simple polygon" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {140, 150}}, @simple_poly) == false
  end

  test "point is outside empty polygons" do
    point = %Geo.Point{coordinates: {0, 0}}

    refute C.point_in_polygon?(point, %Geo.Polygon{coordinates: []})
    refute C.point_in_polygon?(point, %Geo.Polygon{coordinates: [[]]})
    refute C.point_in_polygon?(point, %Geo.MultiPolygon{coordinates: []})
  end

  test "point inside concave polygon" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {75, 75}}, @concave_poly) == true
  end

  test "point outside concave polygon" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {25, 50}}, @concave_poly) == false
  end

  # ---------------------------------------------------------------------------
  # point_in_polygon? — polygon with hole
  # Mirrors: TurfJS "boolean-point-in-polygon -- poly with hole"
  # ---------------------------------------------------------------------------

  @fixture poly_hole: "point_in_polygon/poly-with-hole.geojson"
  test "point in hole is outside polygon", ctx do
    pt_in_hole = %Geo.Point{coordinates: {-86.69208526611328, 36.20373274711739}}
    assert C.point_in_polygon?(pt_in_hole, ctx.poly_hole) == false
  end

  @fixture poly_hole: "point_in_polygon/poly-with-hole.geojson"
  test "point in poly but not hole is inside", ctx do
    pt_in_poly = %Geo.Point{coordinates: {-86.72229766845702, 36.20258997094334}}
    assert C.point_in_polygon?(pt_in_poly, ctx.poly_hole) == true
  end

  @fixture poly_hole: "point_in_polygon/poly-with-hole.geojson"
  test "point outside poly-with-hole is outside", ctx do
    pt_outside = %Geo.Point{coordinates: {-86.75079345703125, 36.18527313913089}}
    assert C.point_in_polygon?(pt_outside, ctx.poly_hole) == false
  end

  # ---------------------------------------------------------------------------
  # point_in_polygon? — multipolygon with hole
  # Mirrors: TurfJS "boolean-point-in-polygon -- multipolygon with hole"
  # ---------------------------------------------------------------------------

  @fixture multipoly_hole: "point_in_polygon/multipoly-with-hole.geojson"
  test "point in hole of multipoly is outside", ctx do
    pt_in_hole = %Geo.Point{coordinates: {-86.69208526611328, 36.20373274711739}}
    assert C.point_in_polygon?(pt_in_hole, ctx.multipoly_hole) == false
  end

  @fixture multipoly_hole: "point_in_polygon/multipoly-with-hole.geojson"
  test "point in multipoly ring (not hole) is inside", ctx do
    pt_in_poly = %Geo.Point{coordinates: {-86.72229766845702, 36.20258997094334}}
    assert C.point_in_polygon?(pt_in_poly, ctx.multipoly_hole) == true
  end

  @fixture multipoly_hole: "point_in_polygon/multipoly-with-hole.geojson"
  test "point in first sub-polygon (no hole) is inside", ctx do
    pt_in_poly2 = %Geo.Point{coordinates: {-86.75079345703125, 36.18527313913089}}
    assert C.point_in_polygon?(pt_in_poly2, ctx.multipoly_hole) == true
  end

  @fixture multipoly_hole: "point_in_polygon/multipoly-with-hole.geojson"
  test "point outside all multipoly rings is outside", ctx do
    pt_outside = %Geo.Point{coordinates: {-86.75302505493164, 36.23015046460186}}
    assert C.point_in_polygon?(pt_outside, ctx.multipoly_hole) == false
  end

  # ---------------------------------------------------------------------------
  # point_in_polygon? — boundary behaviour
  # Mirrors: TurfJS "boolean-point-in-polygon -- Boundary test"
  # Covers a representative subset of TurfJS's 37 boundary sub-cases.
  # ---------------------------------------------------------------------------

  @poly1 %Geo.Polygon{
    coordinates: [
      [{10, 10}, {30, 20}, {50, 10}, {30, 0}, {10, 10}]
    ]
  }
  @poly2 %Geo.Polygon{
    coordinates: [
      [{10, 0}, {30, 20}, {50, 0}, {30, 10}, {10, 0}]
    ]
  }
  @poly3 %Geo.Polygon{
    coordinates: [
      [{10, 0}, {30, 20}, {50, 0}, {30, -20}, {10, 0}]
    ]
  }
  @poly5 %Geo.Polygon{
    coordinates: [
      [{0, 20}, {20, 40}, {40, 20}, {20, 0}, {0, 20}],
      [{10, 20}, {20, 30}, {30, 20}, {20, 10}, {10, 20}]
    ]
  }

  # vertices are on boundary — included by default, excluded with ignore_boundary
  test "boundary: vertex on boundary included by default" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {10, 10}}, @poly1) == true
    assert C.point_in_polygon?(%Geo.Point{coordinates: {30, 20}}, @poly1) == true
    assert C.point_in_polygon?(%Geo.Point{coordinates: {50, 10}}, @poly1) == true
  end

  test "boundary: vertex on boundary excluded with ignore_boundary" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {10, 10}}, @poly1, ignore_boundary: true) ==
             false

    assert C.point_in_polygon?(%Geo.Point{coordinates: {30, 20}}, @poly1, ignore_boundary: true) ==
             false
  end

  test "boundary: strictly inside is always true" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {30, 10}}, @poly1) == true

    assert C.point_in_polygon?(%Geo.Point{coordinates: {30, 10}}, @poly1, ignore_boundary: true) ==
             true
  end

  test "boundary: strictly outside is always false" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {0, 10}}, @poly1) == false
    assert C.point_in_polygon?(%Geo.Point{coordinates: {60, 10}}, @poly1) == false
  end

  # poly2: vertex {30, 0} lies on the interior of an edge, not a corner — result is false
  test "boundary: tricky poly2 point on inner vertex is outside" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {30, 0}}, @poly2) == false
  end

  # poly3: {30, 0} is the bottom vertex — result is inside
  test "boundary: poly3 bottom vertex is inside" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {30, 0}}, @poly3) == true
  end

  # poly5 (diamond with diamond hole): hole boundary is a boundary
  test "boundary: hole boundary included by default" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {20, 20}}, @poly5) == false
  end

  test "boundary: outer ring boundary of poly5 included by default" do
    assert C.point_in_polygon?(%Geo.Point{coordinates: {20, 30}}, @poly5) == true
  end

  # ---------------------------------------------------------------------------
  # point_in_polygon? — issue #15 regression
  # https://github.com/Turfjs/turf-inside/issues/15
  # ---------------------------------------------------------------------------

  test "issue #15 regression" do
    pt = %Geo.Point{coordinates: {-9.9964077, 53.8040989}}

    poly = %Geo.Polygon{
      coordinates: [
        [
          {5.080336744095521, 67.89398938540765},
          {0.35070899909145403, 69.32470003971179},
          {-24.453622256504122, 41.146696777884564},
          {-21.6445524714804, 40.43225902006474},
          {5.080336744095521, 67.89398938540765}
        ]
      ]
    }

    assert C.point_in_polygon?(pt, poly) == true
  end

  # ---------------------------------------------------------------------------
  # points_within_polygon — fixture-based
  # Mirrors: TurfJS "turf-points-within-polygon -- point" structure
  # ---------------------------------------------------------------------------

  @fixture points: "points_within_polygon/points.geojson"
  @fixture poly: "points_within_polygon/poly.geojson"
  test "points within polygon", ctx do
    result = C.points_within_polygon(ctx.points, ctx.poly)
    assert length(result) == 3
  end

  @fixture points: "points_within_polygon/points.geojson"
  @fixture multipoly: "points_within_polygon/multipoly.geojson"
  test "points within multipolygon", ctx do
    result = C.points_within_polygon(ctx.points, ctx.multipoly)
    assert length(result) == 4
  end

  # ---------------------------------------------------------------------------
  # nearest_point
  # Mirrors: TurfJS "turf-nearest-point -- points"
  # Target: [-75.4, 39.4], expected nearest: [-75.33, 39.44] (index 14)
  # ---------------------------------------------------------------------------

  @fixture points: "nearest_point/points.geojson"
  test "nearest point from fixture matches TurfJS output", ctx do
    target = %Geo.Point{coordinates: {-75.4, 39.4}}
    assert %Geo.Point{coordinates: {-75.33, 39.44}} = C.nearest_point(target, ctx.points)
  end

  test "nearest_point returns nil for empty list" do
    assert C.nearest_point(%Geo.Point{coordinates: {0, 0}}, []) == nil
  end

  test "empty point collections still validate WGS84 inputs" do
    invalid_target = %Geo.Point{coordinates: {0, 0}, srid: 3857}
    invalid_polygon = %Geo.Polygon{coordinates: [], srid: 3857}

    assert_raise ArgumentError, fn -> C.nearest_point(invalid_target, []) end
    assert_raise ArgumentError, fn -> C.points_within_polygon([], invalid_polygon) end
  end

  test "nearest_point returns the only point in a singleton list" do
    pt = %Geo.Point{coordinates: {10.0, 20.0}}
    assert C.nearest_point(%Geo.Point{coordinates: {0, 0}}, [pt]) == pt
  end

  test "nearest_point ranks candidates by raw distance rather than display rounding" do
    target = %Geo.Point{coordinates: {0, 0}}
    farther = %Geo.Point{coordinates: {0, 0.0008993563365390871}}
    nearer = %Geo.Point{coordinates: {0, 0.0008993293569281753}}

    assert C.nearest_point(target, [farther, nearer], units: :meters) == nearer
  end

  # ---------------------------------------------------------------------------
  # nearest_point_on_line — interior segment snap
  # Mirrors: TurfJS "@turf/nearest-point-on-line" simple LineString case
  # ---------------------------------------------------------------------------

  test "nearest_point_on_line snaps to an interior segment and returns route metadata" do
    point = %Geo.Point{coordinates: {1, 1}}
    line = %Geo.LineString{coordinates: [{0, 0}, {2, 0}]}

    assert {:ok, %Geo.Point{coordinates: {longitude, latitude}, srid: 4326}, metadata} =
             C.nearest_point_on_line(point, line)

    assert_in_delta longitude, 1.0, 1.0e-10
    assert_in_delta latitude, 0.0, 1.0e-10
    assert metadata.segment_index == 0
    assert metadata.line_index == 0
    assert_in_delta metadata.distance, 111.1950802335329, 1.0e-9
    assert_in_delta metadata.location, 111.1950802335329, 1.0e-9
  end

  @fixture interior_case: "nearest_point_on_line/interior.geojson"
  test "nearest_point_on_line matches the TurfJS interior fixture", ctx do
    [line, point] = ctx.interior_case

    assert {:ok, %Geo.Point{coordinates: {longitude, latitude}}, metadata} =
             C.nearest_point_on_line(point, line)

    assert_in_delta longitude, -97.856502, 1.0e-6
    assert_in_delta latitude, 22.270017, 1.0e-6
    assert metadata.segment_index == 1
    assert_in_delta metadata.distance, 2.556271, 1.0e-6
    assert_in_delta metadata.location, 22.137494, 1.0e-6
  end

  test "nearest_point_on_line does not join MultiLineString members" do
    point = %Geo.Point{coordinates: {5, 0}}

    line =
      %Geo.MultiLineString{
        coordinates: [
          [{0, 0}, {1, 0}],
          [{10, 0}, {11, 0}]
        ]
      }

    assert {:ok, %Geo.Point{coordinates: {1, 0}, srid: 4326}, metadata} =
             C.nearest_point_on_line(point, line)

    assert metadata.line_index == 0
    assert metadata.segment_index == 0
    assert_in_delta metadata.distance, 444.7803209341316, 1.0e-10
    assert_in_delta metadata.location, 111.1950802335329, 1.0e-10
  end

  @fixture multiline_case: "nearest_point_on_line/multiline.geojson"
  test "nearest_point_on_line reports the TurfJS MultiLineString member", ctx do
    [line, point] = ctx.multiline_case

    assert {:ok, %Geo.Point{coordinates: {4, 30}}, metadata} =
             C.nearest_point_on_line(point, line)

    assert metadata.line_index == 1
    assert metadata.segment_index == 0
    assert metadata.distance == 0
  end

  test "nearest_point_on_line returns an error for lines without coordinates" do
    assert :error =
             C.nearest_point_on_line(
               %Geo.Point{coordinates: {0, 0}},
               %Geo.LineString{coordinates: []}
             )
  end

  # TurfJS-derived regression fixtures from @turf/nearest-point-on-line.
  @fixture endpoint_case: "nearest_point_on_line/endpoint.geojson"
  test "nearest_point_on_line selects the nearest endpoint for a long arc", ctx do
    [line, point] = ctx.endpoint_case

    assert {:ok, %Geo.Point{coordinates: {25, -70}}, metadata} =
             C.nearest_point_on_line(point, line)

    assert metadata.segment_index == 0
    assert metadata.location > 0
  end

  @fixture duplicate_case: "nearest_point_on_line/duplicate-vertices.geojson"
  test "nearest_point_on_line handles a duplicate leading vertex", ctx do
    [line, point] = ctx.duplicate_case

    assert {:ok, %Geo.Point{coordinates: {-80.191793, 25.885611}}, metadata} =
             C.nearest_point_on_line(point, line, units: :meters)

    assert metadata.distance > 4
    assert metadata.location == 0
  end

  @fixture degenerate_case: "nearest_point_on_line/degenerate.geojson"
  test "nearest_point_on_line handles a fully degenerate line", ctx do
    [line, point] = ctx.degenerate_case

    assert {:ok, ^point, metadata} = C.nearest_point_on_line(point, line)
    assert metadata.distance == 0
    assert metadata.location == 0
  end

  # ---------------------------------------------------------------------------
  # point_on_line? — endpoint and tolerance semantics
  # Mirrors: TurfJS "@turf/boolean-point-on-line"
  # ---------------------------------------------------------------------------

  test "point_on_line? includes endpoints and segment interiors" do
    line = %Geo.LineString{coordinates: [{0, 0}, {2, 0}]}

    assert C.point_on_line?(%Geo.Point{coordinates: {0, 0}}, line)
    assert C.point_on_line?(%Geo.Point{coordinates: {1, 0}}, line)
    refute C.point_on_line?(%Geo.Point{coordinates: {1, 1}}, line)
  end

  test "point_on_line? applies an inclusive tolerance in the requested units" do
    line = %Geo.LineString{coordinates: [{0, 0}, {2, 0}]}
    point = %Geo.Point{coordinates: {1, 0.000008_993_203_637_245_38}}

    assert C.point_on_line?(point, line, tolerance: 1, units: :meters)
    refute C.point_on_line?(point, line, tolerance: 0.99, units: :meters)
  end

  test "point_on_line? returns false for an empty line" do
    refute C.point_on_line?(
             %Geo.Point{coordinates: {0, 0}},
             %Geo.LineString{coordinates: []}
           )
  end

  @fixture zero_length_case: "point_on_line/issue-2750.geojson"
  test "point_on_line? matches TurfJS issue 2750 for zero-length lines", ctx do
    [line, different_longitude, same_longitude] = ctx.zero_length_case

    refute C.point_on_line?(different_longitude, line)
    refute C.point_on_line?(same_longitude, line)
  end

  @fixture points: "nearest_point/points.geojson"
  test "nearest_point respects units option — miles vs kilometers same winner", ctx do
    target = %Geo.Point{coordinates: {-75.4, 39.4}}

    assert C.nearest_point(target, ctx.points, units: :miles) ==
             C.nearest_point(target, ctx.points, units: :kilometers)
  end
end

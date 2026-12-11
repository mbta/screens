defmodule Screens.V2.RDSTest do
  use ExUnit.Case, async: true

  alias Screens.Alerts.Alert
  alias Screens.Headways
  alias Screens.LastTrip.LastTrip
  alias Screens.Lines.Line
  alias Screens.Predictions.Prediction
  alias Screens.RoutePatterns.RoutePattern
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Schedules.Store
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.V2.Departure
  alias Screens.V2.RDS
  alias ScreensConfig.Departures
  alias ScreensConfig.Departures.{Mode, Params, Section}

  import Screens.Inject
  import Screens.TestSupport.AlertLocationBuilder
  import Screens.TestSupport.InformedEntityBuilder
  import Screens.TestSupport.RouteBuilder
  import Mox
  setup :verify_on_exit!

  @alert injected(Alert)
  @departure injected(Departure)
  @headways injected(Headways)
  @route_pattern injected(RoutePattern)
  @schedule injected(Schedule)
  @stop injected(Stop)
  @last_trip injected(LastTrip)

  setup do
    stub(@alert, :fetch, fn _ -> {:ok, []} end)
    stub(@departure, :fetch, fn _, _ -> {:ok, []} end)
    stub(@headways, :get, fn _, _ -> nil end)
    stub(@route_pattern, :fetch, fn _ -> {:ok, []} end)
    stub(@schedule, :fetch, fn _, _ -> {:ok, []} end)
    stub(@stop, :fetch, fn %{ids: ids} -> {:ok, Enum.map(ids, &stop/1)} end)
    stub(@last_trip, :last_trip_departure_times, fn _ -> [] end)
    :ok
  end

  defp no_service(
         destination_keys,
         route_type \\ :bus,
         direction_id \\ nil,
         direction_names \\ []
       ) do
    destinations =
      Enum.map(destination_keys, fn {stop_id, line_id, headsign} ->
        {%Stop{id: stop_id}, %Line{id: line_id}, headsign}
      end)

    %RDS.NoService{
      destinations: destinations,
      direction_id: direction_id,
      routes: [
        route(id: "r1", line_id: "l1", type: route_type, direction_names: direction_names),
        route(id: "r2", line_id: "l2", type: route_type, direction_names: direction_names)
      ]
    }
  end

  defp countdowns(destination_keys, departures) do
    destinations =
      Enum.map(destination_keys, fn {stop_id, line_id, headsign} ->
        {%Stop{id: stop_id}, %Line{id: line_id}, headsign}
      end)

    %RDS.Countdowns{
      destinations: destinations,
      departures: departures
    }
  end

  defp first_trip(stop_id, line_id, headsign, schedule) do
    destinations = [{%Stop{id: stop_id}, %Line{id: line_id}, headsign}]

    %RDS.FirstTrip{
      destinations: destinations,
      first_schedule: schedule
    }
  end

  defp service_ended(destination_keys, schedule, routes, displayed_headsign \\ nil) do
    destinations =
      Enum.map(destination_keys, fn {stop_id, line_id, headsign} ->
        {%Stop{id: stop_id}, %Line{id: line_id}, headsign}
      end)

    %RDS.ServiceEnded{
      destinations: destinations,
      displayed_headsign: displayed_headsign,
      last_schedule: schedule,
      routes: routes
    }
  end

  defp headways(
         destination_keys,
         headsign,
         routes,
         direction_id
       ) do
    destinations =
      Enum.map(destination_keys, fn {stop_id, line_id, headsign} ->
        {%Stop{id: stop_id}, %Line{id: line_id}, headsign}
      end)

    %RDS.Headways{
      destinations: destinations,
      routes: routes,
      displayed_headsign: headsign,
      direction_id: direction_id,
      range: {5, 10}
    }
  end

  defp impacted_by_alert(
         alert,
         destination_keys,
         direction_id,
         headsign,
         alert_location,
         routes,
         mode \\ :rl
       ) do
    destinations =
      Enum.map(destination_keys, fn {stop_id, line_id, headsign} ->
        {%Stop{id: stop_id}, %Line{id: line_id}, headsign}
      end)

    %RDS.ImpactedByAlert{
      alert: alert,
      alert_location: alert_location,
      destinations: destinations,
      direction_id: direction_id,
      displayed_headsign: headsign,
      routes: routes,
      mode: mode
    }
  end

  defp station(id, child_stop_ids) do
    %Stop{id: id, child_stops: Enum.map(child_stop_ids, &stop/1)}
  end

  defp stop(id), do: %Stop{id: id, location_type: 0}

  # Standard test fixture: 3 route patterns across 2 routes and 2 lines
  defp standard_route_patterns(mode) do
    [
      %RoutePattern{
        id: "A",
        headsign: "hA",
        route: route(id: "r1", line_id: "l1", type: Mode.to_route_type(mode)),
        stops: [%Stop{id: "sA"}, %Stop{id: "otherX"}]
      },
      %RoutePattern{
        id: "B",
        headsign: "hB",
        route: route(id: "r2", line_id: "l2", type: Mode.to_route_type(mode)),
        stops: [%Stop{id: "otherA"}, %Stop{id: "sB"}, %Stop{id: "otherY"}]
      },
      %RoutePattern{
        id: "C",
        headsign: "hC",
        route: route(id: "r2", line_id: "l2", type: Mode.to_route_type(mode)),
        stops: [%Stop{id: "sC"}, %Stop{id: "otherZ"}]
      }
    ]
  end

  defp expect_standard_stations(stop_ids) do
    expect(@stop, :fetch, fn %{ids: ^stop_ids} ->
      {:ok, [station("s0", ~w[sA sB]), station("s1", ~w[sC])]}
    end)
  end

  defp expect_standard_route_patterns(stop_ids, patterns \\ nil, mode \\ :bus) do
    patterns = patterns || standard_route_patterns(mode)

    expect(@route_pattern, :fetch, fn %{mode: ^mode, stop_ids: ^stop_ids, typicality: 1} ->
      {:ok, patterns}
    end)
  end

  describe "get/1 with service date" do
    test "reads parsed schedules using the supplied service date" do
      stop_id = inspect(make_ref())
      params = %Params{mode: :gl, stop_ids: [stop_id]}
      date = ~D[2024-10-11]
      now = ~U[2024-10-12 07:59:00Z]
      canonical_params = Map.from_struct(params)

      assert {:ok, _} =
               Store.fetch_dataset(canonical_params, date,
                 fetch_fn: fn _, _, _ -> {:ok, [], nil} end
               )

      on_exit(fn -> Store.Cache.delete(Store.key(canonical_params, date)) end)

      expect(@schedule, :fetch, fn ^canonical_params, ^date ->
        Schedule.fetch(canonical_params, date)
      end)

      assert [{:ok, []}] = RDS.get(%Departures{sections: [%Section{params: params}]}, now)
    end
  end

  describe "get/1 no service" do
    test "creates no service destination from typical route patterns with no departures" do
      stop_ids = ~w[s0 s1]

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [
               {:ok, [no_service([{"sA", "l1", "hA"}, {"sB", "l2", "hB"}, {"sC", "l2", "hC"}])]}
             ]
    end
  end

  describe "get/1 countdowns" do
    test "creates destinations from upcoming predicted and scheduled departures" do
      now = ~U[2024-10-11 12:00:00Z]

      expect(@headways, :get, fn _, _ -> nil end)
      expect(@headways, :get, fn _, _ -> nil end)

      expected_departures_one = [
        %Departure{
          prediction: %Prediction{
            departure_time: ~U[2024-10-11 12:30:00Z],
            route: %Route{id: "r1", line: %Line{id: "l1"}},
            stop: %Stop{id: "s1"},
            trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
          },
          schedule: nil
        }
      ]

      expected_departures_two = [
        %Departure{
          prediction: nil,
          schedule: %Schedule{
            departure_time: ~U[2024-10-11 13:15:00Z],
            route: %Route{id: "r2", line: %Line{id: "l2"}},
            stop: %Stop{id: "s2"},
            trip: %Trip{headsign: "other2", pattern_headsign: "h2"}
          }
        }
      ]

      expect(@departure, :fetch, fn
        %{direction_id: 0, mode: :bus, stop_ids: ["s0"]}, [{:now, ^now} | _] ->
          {
            :ok,
            expected_departures_one ++
              expected_departures_two ++
              [
                %Departure{
                  prediction: %Prediction{
                    # further in the future than the cutoff
                    departure_time: ~U[2024-10-11 14:30:00Z],
                    route: %Route{id: "r3", line: %Line{id: "l3"}, type: :bus},
                    stop: %Stop{id: "s3"},
                    trip: %Trip{headsign: "other3", pattern_headsign: "h3"}
                  },
                  schedule: nil
                }
              ]
          }
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{direction_id: 0, mode: :bus, stop_ids: ["s0"]}}]
      }

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  countdowns(
                    [{"s1", "l1", "h1"}],
                    expected_departures_one
                  ),
                  countdowns(
                    [{"s2", "l2", "h2"}],
                    expected_departures_two
                  )
                ]}
             ]
    end

    test "filters out the drop off only departures at the current stop id and route patterns" do
      now = ~U[2024-10-11 12:00:00Z]
      stop_ids = ~w[s0 s1 s2]

      expected_departures = [
        %Departure{
          prediction: %Prediction{
            arrival_time: ~U[2024-10-11 12:27:00Z],
            departure_time: ~U[2024-10-11 12:30:00Z],
            route: route(id: "r1", line_id: "l1", type: :bus),
            stop: %Stop{id: "s1"},
            trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
          },
          schedule: nil
        }
      ]

      expect(@departure, :fetch, fn
        %{direction_id: 0, mode: :bus, stop_ids: ^stop_ids}, [{:now, ^now} | _] ->
          {
            :ok,
            expected_departures
          }
      end)

      expect(@route_pattern, :fetch, fn %{stop_ids: ^stop_ids} ->
        {:ok,
         [
           %RoutePattern{
             id: "p1",
             headsign: "h2",
             route: route(id: "r2", line_id: "l2", type: :bus),
             stops: [%Stop{id: "s1"}, %Stop{id: "s2"}],
             typicality: 1
           }
         ]}
      end)

      departures = %Departures{
        sections: [
          %Section{params: %Params{direction_id: 0, mode: :bus, stop_ids: ["s0", "s1", "s2"]}}
        ]
      }

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  countdowns([{"s1", "l1", "h1"}], expected_departures),
                  no_service([{"s1", "l2", "h2"}], :bus, 0)
                ]}
             ]
    end

    test "filters out cancelled departures for stops with headways" do
      now = ~U[2026-01-01 12:00:00Z]

      stub(@headways, :get, fn "s0", ^now -> {5, 10} end)

      expected_departures = [
        %Departure{
          prediction: %Prediction{
            arrival_time: ~U[2026-01-01 12:27:00Z],
            departure_time: ~U[2026-01-01 12:28:00Z],
            route: %Route{id: "r1", line: %Line{id: "l1"}, type: :subway},
            stop: %Stop{id: "s0"},
            trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
          },
          schedule: nil
        }
      ]

      skipped_departure = %Departure{
        prediction: %Prediction{
          arrival_time: nil,
          departure_time: nil,
          schedule_relationship: :skipped,
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :subway},
          stop: %Stop{id: "s0"},
          trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
        },
        schedule: %Schedule{
          arrival_time: ~U[2026-01-01 12:37:00Z],
          departure_time: ~U[2026-01-01 12:38:00Z],
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :subway},
          stop: %Stop{id: "s0"},
          trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
        }
      }

      expect(@departure, :fetch, fn
        %{direction_id: 0, mode: :rl, stop_ids: ["s0"]}, [{:now, ^now} | _] ->
          {:ok, [skipped_departure | expected_departures]}
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{direction_id: 0, mode: :rl, stop_ids: ["s0"]}}]
      }

      assert RDS.get(departures, now) ==
               [{:ok, [countdowns([{"s0", "l1", "h1"}], expected_departures)]}]
    end

    test "considers cancelled departures in deciding whether to produce no-service states" do
      now = ~U[2026-01-01 12:00:00Z]

      stub(@headways, :get, fn "s0", ^now -> {5, 10} end)

      skipped_departure = %Departure{
        prediction: %Prediction{
          arrival_time: nil,
          departure_time: nil,
          schedule_relationship: :skipped,
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :subway},
          stop: %Stop{id: "s0"},
          trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
        },
        schedule: %Schedule{
          arrival_time: ~U[2026-01-01 12:37:00Z],
          departure_time: ~U[2026-01-01 12:38:00Z],
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :subway},
          stop: %Stop{id: "s0"},
          trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
        }
      }

      expect(@departure, :fetch, fn
        %{direction_id: 0, mode: :rl, stop_ids: ["s0"]}, [{:now, ^now} | _] ->
          {:ok, [skipped_departure]}
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{direction_id: 0, mode: :rl, stop_ids: ["s0"]}}]
      }

      # The destination has a cancelled departure which is not presented (due to the stop having
      # headways); we should not produce "no service today" or "service ended"
      assert RDS.get(departures, now) == [{:ok, []}]
    end

    test "considers cancelled bus departures in deciding whether to produce no-service states" do
      now = ~U[2026-01-01 12:00:00Z]

      skipped_departure = %Departure{
        prediction: %Prediction{
          arrival_time: nil,
          departure_time: nil,
          schedule_relationship: :skipped,
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :bus},
          stop: %Stop{id: "s0"},
          trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
        },
        schedule: %Schedule{
          arrival_time: ~U[2026-01-01 12:37:00Z],
          departure_time: ~U[2026-01-01 12:38:00Z],
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :bus},
          stop: %Stop{id: "s0"},
          trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
        }
      }

      expect(@departure, :fetch, fn
        %{direction_id: 0, mode: :bus, stop_ids: ["s0"]}, [{:now, ^now} | _] ->
          {:ok, [skipped_departure]}
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{direction_id: 0, mode: :bus, stop_ids: ["s0"]}}]
      }

      assert RDS.get(departures, now) == [{:ok, []}]
    end

    test "handles commuter rail route without typicality 1 route pattern" do
      now = ~U[2024-10-11 10:00:00Z]
      stop_ids = ~w[s0]

      commuter_rail_route =
        route(id: "CR-Greenbush", line_id: "l1", type: :rail)

      first_schedule = %Schedule{
        departure_time: ~U[2024-10-11 09:00:00Z],
        route: commuter_rail_route,
        stop: %Stop{id: "sA"},
        trip: %Trip{headsign: "Greenbush", pattern_headsign: "Greenbush"}
      }

      second_schedule = %Schedule{
        departure_time: ~U[2024-10-11 13:00:00Z],
        route: commuter_rail_route,
        stop: %Stop{id: "sA"},
        trip: %Trip{headsign: "Greenbush", pattern_headsign: "Greenbush"}
      }

      canonical_pattern = %RoutePattern{
        id: "CR-Greenbush",
        canonical?: true,
        typicality: 2,
        headsign: "Greenbush",
        route: commuter_rail_route,
        stops: [%Stop{id: "sA"}, %Stop{id: "sTerminal"}]
      }

      expect(@route_pattern, :fetch, fn params ->
        assert %{mode: :cr, stop_ids: ^stop_ids, canonical?: true} = params
        refute Map.has_key?(params, :typicality)

        {:ok, [canonical_pattern]}
      end)

      expect(@stop, :fetch, fn %{ids: ^stop_ids} ->
        {:ok, [station("s0", ["sA"])]}
      end)

      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _service_date ->
        {:ok, [first_schedule, second_schedule]}
      end)

      scheduled_departure = %Departure{schedule: second_schedule}

      expect(@departure, :fetch, fn
        %{mode: :cr, stop_ids: ^stop_ids}, [{:now, ^now} | _opts] ->
          {:ok, [scheduled_departure]}
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :cr, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures, now) == [
               {:ok, [countdowns([{"sA", "l1", "Greenbush"}], [scheduled_departure])]}
             ]
    end
  end

  describe "get/1 first trip" do
    test "creates first trip state when in the early morning with no headways" do
      now = ~U[2024-10-11 10:44:00Z]
      stop_ids = ~w[s0 s1]

      first_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :bus},
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA"}
        }

      second_schedule = %Schedule{
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: %Route{id: "r2", line: %Line{id: "l2"}, type: :bus},
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h2", pattern_headsign: "hB"}
      }

      third_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{id: "r2", line: %Line{id: "l2"}, type: :bus},
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC"}
        }

      all_schedules = [first_schedule, second_schedule, third_schedule]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)
      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  first_trip("sA", "l1", "hA", first_schedule),
                  first_trip("sB", "l2", "hB", second_schedule),
                  first_trip("sC", "l2", "hC", third_schedule)
                ]}
             ]
    end

    test "creates first trip state when in the early morning adjusted for headways" do
      now = ~U[2024-10-11 10:34:00Z]
      stop_ids = ~w[s0 s1]

      first_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :bus},
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA"}
        }

      second_schedule = %Schedule{
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: %Route{id: "r2", line: %Line{id: "l2"}, type: :bus},
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h2", pattern_headsign: "hB"}
      }

      third_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{id: "r2", line: %Line{id: "l2"}, type: :bus},
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC"}
        }

      all_schedules = [first_schedule, second_schedule, third_schedule]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      stub(@headways, :get, fn _, _ -> {5, 10} end)

      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)
      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  first_trip("sA", "l1", "hA", first_schedule),
                  first_trip("sB", "l2", "hB", second_schedule),
                  first_trip("sC", "l2", "hC", third_schedule)
                ]}
             ]
    end
  end

  describe "get/1 service ended" do
    test "creates service ended state when after last scheduled departure" do
      now = ~U[2024-10-11 10:50:00Z]
      stop_ids = ~w[s0 s1]
      route_one = route(id: "r1", line_id: "l1", type: :bus)
      route_two = route(id: "r2", line_id: "l2", type: :bus)

      first_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: route_one,
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA"}
        }

      second_schedule = %Schedule{
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: route_two,
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h2", pattern_headsign: "hB"}
      }

      third_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: route_two,
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC"}
        }

      all_schedules = [first_schedule, second_schedule, third_schedule]

      expected_routes = [route_one, route_two]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      stub(@headways, :get, fn _, _ -> {5, 10} end)

      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)
      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  service_ended(
                    [{"sA", "l1", "hA"}, {"sB", "l2", "hB"}, {"sC", "l2", "hC"}],
                    nil,
                    expected_routes
                  )
                ]}
             ]
    end

    test "creates service ended state when after last scheduled departure, same headsigns" do
      now = ~U[2024-10-11 10:50:00Z]
      stop_ids = ~w[s0 s1]

      route_one = route(id: "r1", line_id: "l1", type: :bus)
      route_two = route(id: "r2", line_id: "l2", type: :bus)

      first_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: route_one,
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "h1"}
        }

      second_schedule = %Schedule{
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: route_two,
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h1", pattern_headsign: "h1"}
      }

      third_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: route_two,
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h1", pattern_headsign: "h1"}
        }

      all_schedules = [first_schedule, second_schedule, third_schedule]

      expected_routes = [route_one, route_two]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      stub(@headways, :get, fn _, _ -> {5, 10} end)

      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)
      expect_standard_stations(stop_ids)

      patterns = [
        %RoutePattern{
          id: "A",
          headsign: "h1",
          route: route_one,
          stops: [%Stop{id: "sA"}, %Stop{id: "otherX"}]
        },
        %RoutePattern{
          id: "B",
          headsign: "h1",
          route: route_two,
          stops: [%Stop{id: "otherA"}, %Stop{id: "sB"}, %Stop{id: "otherY"}]
        },
        %RoutePattern{
          id: "C",
          headsign: "h1",
          route: route_two,
          stops: [%Stop{id: "sC"}, %Stop{id: "otherZ"}]
        }
      ]

      expect(@route_pattern, :fetch, fn %{mode: :bus, stop_ids: ^stop_ids, typicality: 1} ->
        {:ok, patterns}
      end)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  service_ended(
                    [{"sA", "l1", "h1"}, {"sB", "l2", "h1"}, {"sC", "l2", "h1"}],
                    nil,
                    expected_routes,
                    "h1"
                  )
                ]}
             ]
    end

    test "creates service ended state before last scheduled departure, same direction names" do
      now = ~U[2024-10-11 10:44:53Z]
      stop_ids = ~w[s0 s1]

      first_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r1",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA", direction_id: 0},
          direction_id: 0
        }

      second_schedule = %Schedule{
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: %Route{
          id: "r2",
          line: %Line{id: "l1"},
          type: :bus,
          direction_names: ["Northbound", "Southbound"]
        },
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 0},
        direction_id: 0
      }

      third_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "hC", pattern_headsign: "hC", direction_id: 0},
          direction_id: 0
        }

      expected_routes = [
        %Route{
          id: "r1",
          line: %Line{id: "l1"},
          type: :bus,
          direction_names: ["Northbound", "Southbound"]
        },
        %Route{
          id: "r2",
          line: %Line{id: "l1"},
          type: :bus,
          direction_names: ["Northbound", "Southbound"]
        }
      ]

      all_schedules = [first_schedule, second_schedule, third_schedule]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      stub(@headways, :get, fn _, _ -> {5, 10} end)

      expect(@departure, :fetch, fn
        %{direction_id: :both, mode: :bus, stop_ids: ^stop_ids}, [{:now, ^now} | _] ->
          {:ok, []}
      end)

      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)
      expect_standard_stations(stop_ids)

      patterns = [
        %RoutePattern{
          id: "A",
          headsign: "hA",
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :bus},
          stops: [%Stop{id: "sA"}, %Stop{id: "otherX"}]
        },
        %RoutePattern{
          id: "B",
          headsign: "hB",
          route: %Route{id: "r2", line: %Line{id: "l1"}, type: :bus},
          stops: [%Stop{id: "otherA"}, %Stop{id: "sB"}, %Stop{id: "otherY"}]
        },
        %RoutePattern{
          id: "C",
          headsign: "hC",
          route: %Route{id: "r2", line: %Line{id: "l1"}, type: :bus},
          stops: [%Stop{id: "sC"}, %Stop{id: "otherZ"}]
        }
      ]

      expect(@route_pattern, :fetch, fn %{mode: :bus, stop_ids: ^stop_ids, typicality: 1} ->
        {:ok, patterns}
      end)

      expect(@last_trip, :last_trip_departure_times, fn {"sA", "l1", "hA"} ->
        [~U[2024-10-11 10:43:50Z]]
      end)

      expect(@last_trip, :last_trip_departure_times, fn {"sB", "l1", "hB"} ->
        [~U[2024-10-11 10:43:50Z]]
      end)

      expect(@last_trip, :last_trip_departure_times, fn {"sC", "l1", "hC"} ->
        [~U[2024-10-11 10:43:50Z]]
      end)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  service_ended(
                    [{"sA", "l1", "hA"}, {"sB", "l1", "hB"}, {"sC", "l1", "hC"}],
                    nil,
                    expected_routes,
                    "Northbound"
                  )
                ]}
             ]
    end

    test "creates service ended state before last scheduled departure with last trip flagged for Red Trunk" do
      now = ~U[2024-10-11 10:44:53Z]
      stop_ids = ~w[70061 70063]

      first_schedule =
        %Schedule{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :bus},
          stop: %Stop{id: "70061"},
          trip: %Trip{headsign: "Alewife", pattern_headsign: "Alewife", direction_id: 0}
        }

      all_schedules = [first_schedule]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      expect(@departure, :fetch, fn
        %{direction_id: :both, mode: :bus, stop_ids: ^stop_ids}, [{:now, ^now} | _] ->
          {:ok, []}
      end)

      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)

      expect(@stop, :fetch, fn %{ids: ^stop_ids} ->
        {:ok, [station("70061", ~w[70061])]}
      end)

      patterns = [
        %RoutePattern{
          id: "A",
          headsign: "Alewife",
          route: %Route{id: "r1", line: %Line{id: "l1"}, type: :subway},
          stops: [%Stop{id: "70061"}, %Stop{id: "last_stop"}]
        }
      ]

      expect(@route_pattern, :fetch, fn %{mode: :bus, stop_ids: ^stop_ids, typicality: 1} ->
        {:ok, patterns}
      end)

      expect(@last_trip, :last_trip_departure_times, fn {"70061", "l1", "Alewife"} ->
        [~U[2024-10-11 10:43:50Z], ~U[2024-10-11 10:42:50Z]]
      end)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  service_ended(
                    [{"70061", "l1", "Alewife"}],
                    first_schedule,
                    [
                      %Route{id: "r1", line: %Line{id: "l1"}, type: :bus}
                    ],
                    "Alewife"
                  )
                ]}
             ]
    end
  end

  describe "get/1 headways" do
    test "creates headways for destinations" do
      now = ~U[2024-10-11 11:44:00Z]
      stop_ids = ~w[s0 s1]

      first_schedule_one =
        %Schedule{
          id: "Test ID 11",
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r1",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA", direction_id: 0}
        }

      last_schedule_one =
        %Schedule{
          id: "Test ID 12",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r1",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA", direction_id: 0}
        }

      first_schedule_two = %Schedule{
        id: "Test ID 21",
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: %Route{
          id: "r2",
          line: %Line{id: "l2"},
          type: :bus,
          direction_names: ["Eastbound", "Westbound"]
        },
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 1}
      }

      last_schedule_two =
        %Schedule{
          id: "Test ID 22",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sB"},
          trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 1}
        }

      first_schedule_three =
        %Schedule{
          id: "Test ID 31",
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC", direction_id: 0}
        }

      last_schedule_three =
        %Schedule{
          id: "Test ID 32",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC", direction_id: 0}
        }

      all_schedules = [
        first_schedule_one,
        last_schedule_one,
        first_schedule_two,
        last_schedule_two,
        first_schedule_three,
        last_schedule_three
      ]

      expected_routes = [
        %Screens.Routes.Route{
          direction_destinations: nil,
          direction_names: ["Northbound", "Southbound"],
          id: "r1",
          line: %Screens.Lines.Line{id: "l1", long_name: nil, short_name: nil, sort_order: nil},
          long_name: nil,
          short_name: nil,
          type: :bus
        },
        %Screens.Routes.Route{
          id: "r2",
          short_name: nil,
          long_name: nil,
          direction_names: ["Eastbound", "Westbound"],
          direction_destinations: nil,
          type: :bus,
          line: %Screens.Lines.Line{id: "l2", long_name: nil, short_name: nil, sort_order: nil}
        }
      ]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      stub(@headways, :get, fn _, _ -> {5, 10} end)
      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)
      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  headways(
                    [{"sA", "l1", "hA"}, {"sB", "l2", "hB"}, {"sC", "l2", "hC"}],
                    nil,
                    expected_routes,
                    nil
                  )
                ]}
             ]
    end

    test "removes headways when similar destination with line/direction_id is in Countdowns state" do
      now = ~U[2024-10-11 11:44:00Z]
      stop_ids = ~w[s0 s1]

      first_schedule_one =
        %Schedule{
          id: "Test ID 11",
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r1",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA", direction_id: 0}
        }

      last_schedule_one =
        %Schedule{
          id: "Test ID 12",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r1",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA", direction_id: 0}
        }

      first_schedule_two = %Schedule{
        id: "Test ID 21",
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: %Route{
          id: "r2",
          line: %Line{id: "l2"},
          type: :bus,
          direction_names: ["Eastbound", "Westbound"]
        },
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 1}
      }

      last_schedule_two =
        %Schedule{
          id: "Test ID 22",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sB"},
          trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 1}
        }

      first_schedule_three =
        %Schedule{
          id: "Test ID 31",
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC", direction_id: 0}
        }

      last_schedule_three =
        %Schedule{
          id: "Test ID 32",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC", direction_id: 0}
        }

      all_schedules = [
        first_schedule_one,
        last_schedule_one,
        first_schedule_two,
        last_schedule_two,
        first_schedule_three,
        last_schedule_three
      ]

      expected_route_a = [
        %Screens.Routes.Route{
          direction_destinations: nil,
          direction_names: ["Northbound", "Southbound"],
          id: "r1",
          line: %Screens.Lines.Line{id: "l1", long_name: nil, short_name: nil, sort_order: nil},
          long_name: nil,
          short_name: nil,
          type: :bus
        }
      ]

      expected_route_c = [
        %Screens.Routes.Route{
          id: "r2",
          short_name: nil,
          long_name: nil,
          direction_names: ["Eastbound", "Westbound"],
          direction_destinations: nil,
          type: :bus,
          line: %Screens.Lines.Line{id: "l2", long_name: nil, short_name: nil, sort_order: nil}
        }
      ]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      departure_overlapping_with_headway = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sE"},
          trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 1}
        },
        schedule: nil
      }

      stub(@headways, :get, fn _, _ -> {5, 10} end)
      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)

      expect(@departure, :fetch, fn
        %{direction_id: :both, mode: :bus, stop_ids: ^stop_ids}, [{:now, ^now} | _] ->
          {:ok, [departure_overlapping_with_headway]}
      end)

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      assert RDS.get(departures, now) == [
               {:ok,
                [
                  countdowns([{"sE", "l2", "hB"}], [departure_overlapping_with_headway]),
                  headways([{"sA", "l1", "hA"}], "hA", expected_route_a, 0),
                  headways([{"sC", "l2", "hC"}], "hC", expected_route_c, 0)
                ]}
             ]
    end
  end

  describe "get/1 alerts" do
    test "creates ImpactedByAlert destination for those affected by an alert that affects the home stop" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]
      route_one = route(id: "r1", line_id: "l1", type: :subway)
      route_three = route(id: "r3", line_id: "l3", type: :subway)

      alert = %Alert{
        id: "1",
        effect: :suspension,
        informed_entities: [
          ie(stop_id: "sA", route: route_one),
          ie(stop_id: "s0", route: route_three)
        ],
        active_period: [{now, nil}]
      }

      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok, [alert]}
      end)

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids, nil, :rl)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :rl, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [
               {:ok,
                [
                  impacted_by_alert(
                    alert,
                    [{"sA", "l1", "hA"}],
                    nil,
                    "hA",
                    alert_location(
                      location: :inside,
                      affected_stops: [[%Screens.Stops.Stop{id: "sA"}]]
                    ),
                    [route_one]
                  ),
                  no_service([{"sB", "l2", "hB"}], :subway),
                  no_service([{"sC", "l2", "hC"}], :subway)
                ]}
             ]
    end

    test "creates ImpactedByAlert destination, has a combined headsign with a direction id" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]
      mode = :rl

      route_one =
        route(
          id: "r1",
          line_id: "l1",
          type: :subway,
          direction_names: ["East", "West"],
          direction_id: 0
        )

      route_two =
        route(
          id: "r2",
          line_id: "l2",
          type: :subway,
          direction_names: ["East", "West"],
          direction_id: 0
        )

      alert = %Alert{
        id: "1",
        effect: :suspension,
        informed_entities: [
          ie(stop_id: "sB", route: route_two),
          ie(stop_id: "sC", route: route_two)
        ],
        active_period: [{now, nil}]
      }

      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok, [alert]}
      end)

      expect_standard_stations(stop_ids)

      patterns = [
        %RoutePattern{
          id: "A",
          headsign: "hA",
          route: route_one,
          stops: [%Stop{id: "sA"}, %Stop{id: "otherX"}]
        },
        %RoutePattern{
          id: "B",
          headsign: "hB",
          route: route_two,
          stops: [%Stop{id: "otherA"}, %Stop{id: "sB"}, %Stop{id: "otherY"}]
        },
        %RoutePattern{
          id: "C",
          headsign: "hC",
          route: route_two,
          stops: [%Stop{id: "sC"}, %Stop{id: "otherZ"}]
        }
      ]

      expect(@route_pattern, :fetch, fn %{mode: ^mode, stop_ids: ^stop_ids, typicality: 1} ->
        {:ok, patterns}
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :rl, stop_ids: stop_ids, direction_id: 0}}]
      }

      assert RDS.get(departures) == [
               {:ok,
                [
                  impacted_by_alert(
                    alert,
                    [{"sB", "l2", "hB"}, {"sC", "l2", "hC"}],
                    0,
                    "Eastbound",
                    alert_location(
                      location: :inside,
                      direction_id: 0,
                      affected_stops: [
                        [%Screens.Stops.Stop{id: "sB"}],
                        [%Screens.Stops.Stop{id: "sC"}]
                      ]
                    ),
                    [route_two]
                  ),
                  no_service([{"sA", "l1", "hA"}], :subway, 0, ["East", "West"])
                ]}
             ]
    end

    test "creates ImpactedByAlert for destinations affected by alert on entire route" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]

      alert = %Alert{
        id: "1",
        effect: :suspension,
        informed_entities: [ie(route_id: "r1")],
        active_period: [{now, nil}]
      }

      # Alert affects entire route r1 (no direction_id, no stop)
      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok, [alert]}
      end)

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids, nil, :rl)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :rl, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [
               {:ok,
                [
                  impacted_by_alert(
                    alert,
                    [{"sA", "l1", "hA"}],
                    nil,
                    "hA",
                    alert_location(location: :inside, affected_stops: [[]]),
                    [
                      route(id: "r1", line_id: "l1", type: :subway),
                      route(id: "r2", line_id: "l2", type: :subway)
                    ]
                  ),
                  no_service([{"sB", "l2", "hB"}], :subway),
                  no_service([{"sC", "l2", "hC"}], :subway)
                ]}
             ]
    end

    test "creates ImpactedByAlert for destinations affected by alert on route in one direction" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]

      alert = %Alert{
        id: "1",
        effect: :suspension,
        informed_entities: [ie(route_id: "r2", direction_id: 0, stop_id: "sB")],
        active_period: [{now, nil}]
      }

      # Alert affects route r2 in direction 0 only
      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok, [alert]}
      end)

      expect_standard_stations(stop_ids)

      expect(@route_pattern, :fetch, fn %{mode: :rl, stop_ids: ^stop_ids, typicality: 1} ->
        {:ok,
         [
           %RoutePattern{
             id: "A",
             headsign: "hA",
             route: route(id: "r1", line_id: "l1", type: :subway),
             stops: [%Stop{id: "sA"}, %Stop{id: "otherX"}],
             direction_id: 1
           },
           %RoutePattern{
             id: "B",
             headsign: "hB",
             route: route(id: "r2", line_id: "l2", type: :subway),
             stops: [%Stop{id: "sB"}, %Stop{id: "otherA"}, %Stop{id: "otherY"}],
             direction_id: 0
           },
           %RoutePattern{
             id: "C",
             headsign: "hC",
             route: route(id: "r2", line_id: "l2", type: :subway),
             stops: [%Stop{id: "sC"}, %Stop{id: "otherZ"}],
             direction_id: 1
           }
         ]}
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :rl, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [
               {:ok,
                [
                  impacted_by_alert(
                    alert,
                    [{"sB", "l2", "hB"}],
                    0,
                    "hB",
                    alert_location(
                      location: :inside,
                      direction_id: 0,
                      affected_stops: [[%Screens.Stops.Stop{id: "sB"}]]
                    ),
                    [
                      route(id: "r1", line_id: "l1", type: :subway),
                      route(id: "r2", line_id: "l2", type: :subway)
                    ]
                  ),
                  no_service([{"sA", "l1", "hA"}], :subway),
                  no_service([{"sC", "l2", "hC"}], :subway)
                ]}
             ]
    end

    test "creates ImpactedByAlert for destination affected by alert on route type, multiple lines" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]

      alert = %Alert{
        id: "1",
        effect: :detour,
        informed_entities: [ie(route_type: 3)],
        active_period: [{now, nil}]
      }

      # Alert affects all bus routes (route_type 3)
      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok, [alert]}
      end)

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      # All destinations are affected since the alert targets the entire bus route type
      assert RDS.get(departures) == [
               {:ok,
                [
                  impacted_by_alert(
                    alert,
                    [{"sA", "l1", "hA"}],
                    nil,
                    "hA",
                    alert_location(
                      location: :inside,
                      affected_stops: [
                        [
                          %Screens.Stops.Stop{id: "sA"},
                          %Screens.Stops.Stop{id: "otherX"}
                        ]
                      ]
                    ),
                    [
                      route(id: "r1", line_id: "l1", type: :bus),
                      route(id: "r2", line_id: "l2", type: :bus)
                    ],
                    :bus
                  ),
                  impacted_by_alert(
                    alert,
                    [{"sB", "l2", "hB"}, {"sC", "l2", "hC"}],
                    nil,
                    nil,
                    alert_location(
                      location: :inside,
                      affected_stops: [
                        [
                          %Screens.Stops.Stop{id: "otherA"},
                          %Screens.Stops.Stop{id: "sB"},
                          %Screens.Stops.Stop{id: "otherY"}
                        ],
                        [
                          %Screens.Stops.Stop{id: "sC"},
                          %Screens.Stops.Stop{id: "otherZ"}
                        ]
                      ]
                    ),
                    [
                      route(id: "r1", line_id: "l1", type: :bus),
                      route(id: "r2", line_id: "l2", type: :bus)
                    ],
                    :bus
                  )
                ]}
             ]
    end

    test "creates NoService for destinations not affected by alerts" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]

      # Alert that affects another route type, another route, and another stop
      # None of the destinations should be affected
      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok,
         [
           %Alert{
             id: "1",
             effect: :suspension,
             informed_entities: [
               ie(route_id: "4"),
               ie(route_id: "otherRoute"),
               ie(stop_id: "otherStop")
             ],
             active_period: [{now, nil}]
           }
         ]}
      end)

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      departures = %Departures{
        sections: [
          %Section{params: %Params{mode: :bus, stop_ids: stop_ids}}
        ]
      }

      assert RDS.get(departures) == [
               {:ok, [no_service([{"sA", "l1", "hA"}, {"sB", "l2", "hB"}, {"sC", "l2", "hC"}])]}
             ]
    end

    test "returns nil for destinations affected by alert but not a supported effect" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]

      alert = %Alert{
        id: "1",
        effect: :detour,
        informed_entities: [ie(route_id: "r1")],
        active_period: [{now, nil}]
      }

      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok, [alert]}
      end)

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids, nil, :rl)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :rl, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [
               {:ok,
                [
                  no_service([{"sB", "l2", "hB"}, {"sC", "l2", "hC"}], :subway)
                ]}
             ]
    end

    test "returns combined ImpactedByAlert for multiple destinations affected by the same alert" do
      stop_ids = ~w[s0 s1]
      now = ~U[2024-10-11 10:44:00Z]

      alert = %Alert{
        id: "1",
        effect: :suspension,
        informed_entities: [ie(route_id: "r2")],
        active_period: [{now, nil}]
      }

      expect(@alert, :fetch, fn [activities: [:board], stop_ids: ["s0", "s1"]] ->
        {:ok, [alert]}
      end)

      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids, nil, :rl)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :rl, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [
               {:ok,
                [
                  impacted_by_alert(
                    alert,
                    [{"sB", "l2", "hB"}, {"sC", "l2", "hC"}],
                    nil,
                    nil,
                    alert_location(
                      location: :inside,
                      affected_stops: [[], []],
                      direction_id: nil
                    ),
                    [
                      route(id: "r1", line_id: "l1", type: :subway),
                      route(id: "r2", line_id: "l2", type: :subway)
                    ]
                  ),
                  no_service([{"sA", "l1", "hA"}], :subway)
                ]}
             ]
    end
  end

  describe "get/1 no state" do
    test "returns nothing when no state applies" do
      now = ~U[2024-10-11 11:44:00Z]
      stop_ids = ~w[s0 s1]

      first_schedule_one =
        %Schedule{
          id: "Test ID 11",
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r1",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA", direction_id: 0}
        }

      last_schedule_one =
        %Schedule{
          id: "Test ID 12",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r1",
            line: %Line{id: "l1"},
            type: :bus,
            direction_names: ["Northbound", "Southbound"]
          },
          stop: %Stop{id: "sA"},
          trip: %Trip{headsign: "h1", pattern_headsign: "hA", direction_id: 0}
        }

      first_schedule_two = %Schedule{
        id: "Test ID 21",
        departure_time: ~U[2024-10-11 10:45:00Z],
        route: %Route{
          id: "r2",
          line: %Line{id: "l2"},
          type: :bus,
          direction_names: ["Eastbound", "Westbound"]
        },
        stop: %Stop{id: "sB"},
        trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 1}
      }

      last_schedule_two =
        %Schedule{
          id: "Test ID 22",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sB"},
          trip: %Trip{headsign: "h2", pattern_headsign: "hB", direction_id: 1}
        }

      first_schedule_three =
        %Schedule{
          id: "Test ID 31",
          departure_time: ~U[2024-10-11 10:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC", direction_id: 0}
        }

      last_schedule_three =
        %Schedule{
          id: "Test ID 32",
          departure_time: ~U[2024-10-12 01:45:00Z],
          route: %Route{
            id: "r2",
            line: %Line{id: "l2"},
            type: :bus,
            direction_names: ["Eastbound", "Westbound"]
          },
          stop: %Stop{id: "sC"},
          trip: %Trip{headsign: "h3", pattern_headsign: "hC", direction_id: 0}
        }

      all_schedules = [
        first_schedule_one,
        last_schedule_one,
        first_schedule_two,
        last_schedule_two,
        first_schedule_three,
        last_schedule_three
      ]

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      stub(@headways, :get, fn _, _ -> nil end)
      expect(@schedule, :fetch, fn %{stop_ids: ^stop_ids}, _now -> {:ok, all_schedules} end)
      expect_standard_stations(stop_ids)
      expect_standard_route_patterns(stop_ids)

      assert RDS.get(departures, now) == [{:ok, []}]
    end
  end

  describe "get/1 API failure" do
    test "returns :error when stop fetch fails" do
      stop_ids = ~w[s0 s1]

      expect(@stop, :fetch, fn %{ids: ^stop_ids} -> :error end)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [:error]
    end

    test "returns :error when route_pattern fetch fails" do
      stop_ids = ~w[s0 s1]

      expect(@route_pattern, :fetch, fn %{stop_ids: ^stop_ids, typicality: 1} ->
        :error
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures) == [:error]
    end

    test "returns :error when departure fetch fails" do
      now = ~U[2024-10-11 12:00:00Z]
      stop_ids = ~w[s0]

      expect(@departure, :fetch, fn %{stop_ids: ^stop_ids}, [{:now, ^now} | _] ->
        :error
      end)

      departures = %Departures{
        sections: [%Section{params: %Params{mode: :bus, stop_ids: stop_ids}}]
      }

      assert RDS.get(departures, now) == [:error]
    end

    test "returns :error for the failing section when multiple sections exist" do
      now = ~U[2024-10-11 12:00:00Z]
      stop_ids_primary = ~w[s0]
      stop_ids_secondary = ~w[s1]

      expected_departures = [
        %Departure{
          prediction: %Prediction{
            arrival_time: ~U[2024-10-11 12:27:00Z],
            departure_time: ~U[2024-10-11 12:30:00Z],
            route: %Route{id: "r1", line: %Line{id: "l1"}, type: :subway},
            stop: %Stop{id: "s1"},
            trip: %Trip{headsign: "other1", pattern_headsign: "h1"}
          },
          schedule: nil
        }
      ]

      stub(@departure, :fetch, fn %{stop_ids: stop_ids}, [{:now, ^now} | _] ->
        case stop_ids do
          ^stop_ids_primary -> {:ok, expected_departures}
          ^stop_ids_secondary -> :error
        end
      end)

      departures = %Departures{
        sections: [
          %Section{params: %Params{mode: :rl, stop_ids: stop_ids_primary}},
          %Section{params: %Params{mode: :rl, stop_ids: stop_ids_secondary}}
        ]
      }

      assert RDS.get(departures, now) ==
               [
                 {:ok, [countdowns([{"s1", "l1", "h1"}], expected_departures)]},
                 :error
               ]
    end
  end
end

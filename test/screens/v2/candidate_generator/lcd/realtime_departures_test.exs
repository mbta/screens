defmodule Screens.V2.CandidateGenerator.Widgets.Lcd.RealtimeDeparturesTest do
  use ExUnit.Case, async: true

  alias Screens.Alerts.Alert
  alias Screens.Lines.Line
  alias Screens.Predictions.Prediction
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.V2.CandidateGenerator.Widgets.Lcd.RealtimeDepartures
  alias Screens.V2.Departure
  alias Screens.V2.RDS
  alias Screens.V2.WidgetInstance.Departures, as: DeparturesWidget
  alias Screens.V2.WidgetInstance.Departures.{NormalSection, OvernightSection}
  alias Screens.V2.WidgetInstance.DeparturesNoData
  alias ScreensConfig.Alerts
  alias ScreensConfig.ContentSummary
  alias ScreensConfig.Departures, as: DeparturesConfig
  alias ScreensConfig.Departures.{Filters, Header, Layout, Params, Section}
  alias ScreensConfig.Departures.Filters.RouteDirections
  alias ScreensConfig.Departures.Filters.RouteDirections.RouteDirection
  alias ScreensConfig.ElevatorStatus
  alias ScreensConfig.Screen
  alias ScreensConfig.Screen.{BusShelter, PreFare}

  import Screens.TestSupport.AlertLocationBuilder
  import Screens.TestSupport.NormalSectionRowBuilder
  import Screens.TestSupport.RouteBuilder

  import Screens.Inject
  import Mox
  setup :verify_on_exit!
  @rds injected(RDS)

  @now ~U[2020-04-06T10:00:00Z]

  defp build_schedule(route_id, line_id, type \\ :bus, direction_id \\ 0, stop_id \\ nil) do
    route = route(id: route_id, name: "short_name", line_id: line_id, type: type)

    %Schedule{
      id: "",
      arrival_time: ~U[2026-01-01 12:37:00Z],
      direction_id: nil,
      departure_time: ~U[2026-01-01 12:38:00Z],
      route: route,
      trip: %Trip{direction_id: direction_id},
      stop: %Stop{
        id:
          if is_nil(stop_id) do
            ""
          else
            stop_id
          end
      }
    }
  end

  defp build_departure(
         route_id,
         direction_id,
         route_type \\ :bus,
         arrival_time \\ ~U[2026-01-01 12:37:00Z]
       ) do
    %Departure{
      prediction: %Prediction{
        route: %Route{id: route_id, type: route_type},
        trip: %Trip{direction_id: direction_id},
        arrival_time: arrival_time
      }
    }
  end

  defp no_service(stop_id, line_id, headsign) do
    %RDS.NoService{
      destinations: [{%Stop{id: stop_id}, %Line{id: line_id}, headsign}],
      routes: [
        route(id: "r1", line_id: "l1", type: :bus),
        route(id: "r2", line_id: "l2", type: :bus)
      ]
    }
  end

  defp countdowns(stop_id, line_id, headsign, departures) do
    %RDS.Countdowns{
      destinations: [{%Stop{id: stop_id}, %Line{id: line_id}, headsign}],
      departures: departures
    }
  end

  defp first_trip(stop_id, line_id, headsign, schedule) do
    %RDS.FirstTrip{
      destinations: [{%Stop{id: stop_id}, %Line{id: line_id}, headsign}],
      first_schedule: schedule
    }
  end

  defp service_ended(stop_id, line_id, headsign, schedule, routes \\ []) do
    %RDS.ServiceEnded{
      destinations: [{%Stop{id: stop_id}, %Line{id: line_id}, headsign}],
      displayed_headsign: headsign,
      routes: routes,
      last_schedule: schedule
    }
  end

  defp headways(
         stop_id,
         line_id,
         headsign,
         route_id,
         direction_name,
         direction_id,
         name \\ nil
       ) do
    %RDS.Headways{
      destinations: [{%Stop{id: stop_id}, %Line{id: line_id}, headsign}],
      routes: [route(id: route_id, line_id: line_id, name: name)],
      displayed_headsign: direction_name,
      direction_id: direction_id,
      range: {5, 10}
    }
  end

  defp impacted_by_alert(
         alert,
         destinations,
         direction_id,
         displayed_headsign,
         alert_location,
         routes
       ) do
    %RDS.ImpactedByAlert{
      alert: alert,
      alert_location: alert_location,
      destinations: destinations,
      direction_id: direction_id,
      displayed_headsign: displayed_headsign,
      routes: routes
    }
  end

  setup do
    stub(@rds, :get, fn _departures, @now -> [] end)
    :ok
  end

  describe "departures_instances/2" do
    defp build_config(sections_or_route_ids, app_id \\ :bus_shelter_v2) do
      case app_id do
        :bus_shelter_v2 ->
          %Screen{
            app_params: %BusShelter{
              departures: build_departures_config(sections_or_route_ids),
              header: nil,
              footer: nil,
              alerts: nil
            },
            app_id: :bus_shelter_v2,
            vendor: nil,
            device_id: nil,
            name: nil
          }

        :pre_fare_v2 ->
          %Screen{
            app_params: %PreFare{
              departures: build_departures_config(sections_or_route_ids),
              content_summary: %ContentSummary{parent_station_id: "id"},
              elevator_status: %ElevatorStatus{parent_station_id: "id"},
              full_line_map: [],
              header: %Header{
                arrow: :ne,
                subtitle: "This is a subtitle"
              },
              reconstructed_alert_widget: %Alerts{stop_id: "id"},
              template: :duo
            },
            app_id: :pre_fare_v2,
            vendor: nil,
            device_id: nil,
            name: nil
          }

        _ ->
          throw("Non supported app_id #{app_id}")
      end
    end

    defp build_departures_config(sections_or_route_ids) do
      %DeparturesConfig{
        sections:
          case sections_or_route_ids do
            [%Section{} | _] = sections ->
              sections

            route_ids ->
              Enum.map(route_ids, &%Section{params: %Params{mode: :rl, route_ids: [&1]}})
          end
      }
    end

    test "returns DeparturesNoData when all sections come back empty or with errors" do
      config = build_config(["route_A"])

      expect(@rds, :get, fn _departures, @now ->
        [:error, {:ok, []}, :error]
      end)

      assert [%DeparturesNoData{}] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns NormalSection with departures when RDS returns supported and unsupported states" do
      config = build_config(["route_A"])

      schedule = build_schedule("route_two", "line_id_two", :bus, nil, "stop_id")
      departure = build_departure("r1", 0, :bus)

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             countdowns("stop_id_one", "line_id_one", "headsign", [departure]),
             first_trip("stop_id_two", "line_id_two", "test_headsign_two", schedule),
             no_service("stop_id_three", "line_id_three", "test_headsign_three")
           ]}
        ]
      end)

      expected_route =
        route(id: "route_two", line_id: "line_id_two", type: :bus, name: "short_name")

      special_trip =
        special_trip_row(
          direction_id: nil,
          stop_id: "stop_id",
          route: expected_route,
          arrival_time: ~U[2026-01-01 12:37:00Z],
          departure_time: ~U[2026-01-01 12:38:00Z],
          special_trip_type: :first_trip
        )

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %NormalSection{
                     header: %Header{},
                     grouping_type: :time,
                     layout: %Layout{},
                     rows: [
                       ^departure,
                       ^special_trip
                     ]
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns NormalSection with departures and no data sections when we have one section with supported rows" do
      config = build_config(["route_A", "route_B"])

      schedule = build_schedule("route_two", "line_id_two", :bus, nil)
      departure = build_departure("r1", 0, :bus)

      expected_routes = [
        route(id: "r1", line_id: "l1", type: :bus),
        route(id: "r2", line_id: "l2", type: :bus)
      ]

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             countdowns("stop_id_one", "line_id_one", "headsign", [departure]),
             first_trip("stop_id_two", "line_id_two", "test_headsign_two", schedule),
             no_service("stop_id_three", "line_id_three", "test_headsign_three")
           ]},
          {:ok,
           [
             no_service("stop_id_three", "line_id_three", "test_headsign_three")
           ]}
        ]
      end)

      expected_route =
        route(id: "route_two", line_id: "line_id_two", type: :bus, name: "short_name")

      special_trip_row =
        special_trip_row(
          direction_id: nil,
          route: expected_route,
          arrival_time: ~U[2026-01-01 12:37:00Z],
          departure_time: ~U[2026-01-01 12:38:00Z],
          special_trip_type: :first_trip
        )

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %NormalSection{
                     header: %Header{},
                     grouping_type: :time,
                     layout: %Layout{},
                     rows: [
                       ^departure,
                       ^special_trip_row
                     ]
                   },
                   %Screens.V2.WidgetInstance.Departures.NoServiceSection{
                     header: %ScreensConfig.Departures.Header{},
                     headsign: nil,
                     routes: ^expected_routes
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns NormalSection to display if it's header-only, even if other sections have no data" do
      config =
        build_config([
          %Section{params: nil, header: %Header{title: "Test Header"}},
          %Section{params: %Params{mode: :rl, route_ids: ["route_one"]}}
        ])

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok, []},
          {:ok,
           [
             no_service("stop_id_three", "line_id_three", "test_headsign_three")
           ]}
        ]
      end)

      expected_routes = [
        route(id: "r1", line_id: "l1", type: :bus),
        route(id: "r2", line_id: "l2", type: :bus)
      ]

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %NormalSection{
                     grouping_type: :time,
                     header: %Header{title: "Test Header"},
                     mode: nil,
                     rows: []
                   },
                   %Screens.V2.WidgetInstance.Departures.NoServiceSection{
                     header: %ScreensConfig.Departures.Header{},
                     headsign: nil,
                     routes: ^expected_routes
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns NormalSection with departures and service ended" do
      config = build_config(["route_A"])

      schedule = build_schedule("route_two", "line_id_two")
      departure = build_departure("r1", 0, :bus)

      special_trip_row =
        special_trip_row(
          schedule: schedule,
          special_trip_type: :service_ended
        )

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             countdowns("stop_id_one", "line_id_one", "headsign", [departure]),
             service_ended("stop_id_two", "line_id_two", "headsign_two", schedule)
           ]}
        ]
      end)

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %NormalSection{
                     header: %Header{},
                     grouping_type: :time,
                     layout: %Layout{},
                     rows: [
                       ^departure,
                       ^special_trip_row
                     ]
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns NormalSection with departures and headways" do
      config = build_config(["route_A"])

      departure = build_departure("r1", 0, :bus)

      headway =
        headway_row(
          route: route(id: "route_id_one", line_id: "line_id_two"),
          direction_id: 0,
          range: {5, 10},
          displayed_headsign: "Westbound"
        )

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             countdowns("stop_id_one", "line_id_one", "headsign", [departure]),
             headways("stop_id_two", "line_id_two", "headsign", "route_id_one", "Westbound", 0)
           ]}
        ]
      end)

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %NormalSection{
                     header: %Header{},
                     grouping_type: :time,
                     layout: %Layout{},
                     rows: [^departure, ^headway]
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns OvernightSection when section only contains Service Ended" do
      config = build_config(["route_A"])

      schedule_one = build_schedule("route_one", "line_id_one")

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             service_ended("stop_id_one", "line_id_one", "headsign_one", schedule_one, [
               %Route{id: "route_one"}
             ])
           ]}
        ]
      end)

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %OvernightSection{
                     header: %Header{},
                     headsign: "headsign_one",
                     routes: [%Route{id: "route_one"}]
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns NormalSection with a headway row for a HeadwaySection" do
      config = build_config(["route_A"])

      headway =
        headway_row(
          route: route(id: "route_one", line_id: "line_id_one", name: "route_long_name"),
          direction_id: nil,
          range: {5, 10},
          displayed_headsign: "route_long_name"
        )

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             headways(
               "stop_id_one",
               "line_id_one",
               "headsign",
               "route_one",
               nil,
               0,
               "route_long_name"
             )
           ]}
        ]
      end)

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %NormalSection{
                     header: %Header{},
                     grouping_type: :time,
                     layout: %Layout{},
                     rows: [^headway]
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "returns DeparturesWidget after filtering alerts for Bus Shelters" do
      bus_shelter_config = build_config(["route_A"])

      stub(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             impacted_by_alert(
               %Alert{},
               [],
               0,
               "Filtered Alert",
               alert_location(location: :here, affected_stops: [], direction_id: nil),
               []
             )
           ]}
        ]
      end)

      assert [%DeparturesWidget{}] =
               RealtimeDepartures.departures_instances(bus_shelter_config, @now)
    end

    test "combines NormalSections with only alerts in it removing arrows and subtitles" do
      config = build_config(["route_id_one", "route_id_two"], :pre_fare_v2)
      expected_route = route(id: "route_one", name: "short_name", line_id: "line_one")
      destination_one = {%Stop{id: "stop_id_one"}, %Line{id: "line_id_one"}, "headsign_one"}
      destination_two = {%Stop{id: "stop_id_one"}, %Line{id: "line_id_two"}, "headsign_two"}

      alert_row =
        alert_row(
          effect: :shuttle,
          alert_id: "same_id",
          direction_id: 0,
          displayed_headsign: nil,
          route: expected_route,
          location: :inside,
          informed_entity_ids: [],
          stop_id: "stop_id_one"
        )

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             impacted_by_alert(
               %Alert{id: "same_id", effect: :shuttle, informed_entities: []},
               [destination_one],
               0,
               nil,
               alert_location(location: :inside, affected_stops: [], direction_id: nil),
               [expected_route]
             )
           ]},
          {:ok,
           [
             impacted_by_alert(
               %Alert{id: "same_id", effect: :shuttle, informed_entities: []},
               [destination_two],
               0,
               "Combined Alert",
               alert_location(location: :inside, affected_stops: [], direction_id: nil),
               [expected_route]
             )
           ]}
        ]
      end)

      assert [
               %DeparturesWidget{
                 now: @now,
                 order: 0,
                 screen: ^config,
                 sections: [
                   %NormalSection{
                     header: %Header{
                       arrow: "",
                       subtitle: nil
                     },
                     grouping_type: :time,
                     layout: %Layout{},
                     mode: :rl,
                     rows: [^alert_row]
                   }
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end

    test "post process filters departures with included route-directions" do
      config =
        build_config([
          %Section{
            params: %Params{mode: :rl, stop_ids: ["S"]},
            filters: %Filters{
              route_directions: %RouteDirections{
                action: :include,
                targets: [
                  %RouteDirection{route_id: "39", direction_id: 0},
                  %RouteDirection{route_id: "41", direction_id: 0}
                ]
              }
            }
          }
        ])

      included_departure = build_departure("41", 0)
      all_departures = [build_departure("41", 1), included_departure, build_departure("1", 1)]

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             countdowns("bus_route", "line_id_one", "headsign", all_departures)
           ]}
        ]
      end)

      assert [%DeparturesWidget{sections: [%NormalSection{rows: [^included_departure]}]}] =
               RealtimeDepartures.departures_instances(config, @now)
    end

    test "post process filters departures with excludes route-directions" do
      config =
        build_config([
          %Section{
            params: %Params{mode: :rl, stop_ids: ["S"]},
            filters: %Filters{
              route_directions: %RouteDirections{
                action: :exclude,
                targets: [
                  %RouteDirection{route_id: "39", direction_id: 0},
                  %RouteDirection{route_id: "41", direction_id: 0}
                ]
              }
            }
          }
        ])

      excluded_departures = [build_departure("41", 0), build_departure("39", 0)]
      included_departures = [build_departure("41", 1), build_departure("1", 1)]
      all_departures = excluded_departures ++ included_departures

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             countdowns("bus_route", "line_id_one", "headsign", all_departures)
           ]}
        ]
      end)

      assert [%DeparturesWidget{sections: [%NormalSection{rows: ^included_departures}]}] =
               RealtimeDepartures.departures_instances(config, @now)
    end

    test "post process filters departures for sections configured as bidirectional" do
      config =
        build_config([
          %Section{params: %Params{mode: :rl, route_ids: ["A"]}, bidirectional: true},
          %Section{params: %Params{mode: :rl, route_ids: ["B"]}}
        ])

      departure_a_0 = build_departure("A", 0)
      departure_a_1 = build_departure("A", 1)
      departure_b_0 = build_departure("B", 0)

      expect(@rds, :get, fn _departures, @now ->
        [
          {:ok,
           [
             countdowns("bus_route", "line_id_one", "headsign", [
               departure_a_0,
               departure_a_0,
               departure_a_1,
               departure_a_0
             ])
           ]},
          {:ok,
           [countdowns("bus_route", "line_id_one", "headsign", [departure_b_0, departure_b_0])]}
        ]
      end)

      assert [
               %DeparturesWidget{
                 screen: ^config,
                 sections: [
                   %{rows: [^departure_a_0, ^departure_a_1]},
                   %{rows: [^departure_b_0, ^departure_b_0]}
                 ]
               }
             ] = RealtimeDepartures.departures_instances(config, @now)
    end
  end
end

defmodule Screens.V2.RDSManagedHeadwaysTest do
  use ExUnit.Case

  import Mox

  alias Screens.Alerts.Alert
  alias Screens.LastTrip.LastTrip
  alias Screens.Lines.Line
  alias Screens.RoutePatterns.RoutePattern
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.V2.Departure
  alias Screens.V2.RDS
  alias ScreensConfig.Departures
  alias ScreensConfig.Departures.{Params, Section}

  defmodule Provider do
    @behaviour Headways.ScheduleProvider

    @impl true
    def load(request, opts) do
      {:ok, %{schedules: Keyword.fetch!(opts, :schedules), coverage: request.windows}}
    end
  end

  setup :verify_on_exit!

  @tag :tmp_dir
  test "looks up and records the destination's routes at its parent station and direction", %{
    tmp_dir: dir
  } do
    now = ~U[2026-12-16 12:20:00Z]
    parent = "place-pktrm"
    child = "70075"
    route = %Route{id: "Red", line: %Line{id: "line-Red"}, type: :subway}
    other_route = %Route{id: "Orange", line: %Line{id: "line-Orange"}, type: :subway}

    path = Path.join(dir, "comparison.csv")
    recorder = start_supervised!({Screens.HeadwaysComparison, path: path})

    runtime_schedules = [
      normalized_schedules(parent, 1, [5, 15, 35]),
      normalized_schedules(parent, 0, [5, 10, 15]),
      normalized_schedules("place-other", 1, [5, 8, 11])
    ]

    :ok = Supervisor.terminate_child(Screens.Supervisor, Headways.Runtime)

    on_exit(fn ->
      {:ok, _} = Supervisor.restart_child(Screens.Supervisor, Headways.Runtime)
    end)

    handler = "rds-headways-test-#{System.unique_integer([:positive])}"
    test_pid = self()

    :ok =
      :telemetry.attach(
        handler,
        [:headways, :refresh, :success],
        fn _, _, _, pid -> send(pid, :headways_loaded) end,
        test_pid
      )

    on_exit(fn -> :telemetry.detach(handler) end)

    start_supervised!(
      {Headways, schedule_provider: {Provider, schedules: runtime_schedules}, now: fn -> now end}
    )

    assert_receive :headways_loaded, 5_000

    schedules =
      for minute <- [5, 55] do
        %Schedule{
          departure_time: DateTime.add(~U[2026-12-16 12:00:00Z], minute * 60),
          route: route,
          stop: %Stop{id: child},
          trip: %Trip{direction_id: 1, headsign: "Ashmont", pattern_headsign: "Ashmont"}
        }
      end

    patterns = [
      %RoutePattern{
        route: route,
        direction_id: 1,
        headsign: "Ashmont",
        stops: [%Stop{id: child}, %Stop{id: "terminal"}]
      },
      %RoutePattern{
        route: other_route,
        direction_id: 1,
        headsign: "Forest Hills",
        stops: [%Stop{id: "other"}, %Stop{id: "terminal"}]
      }
    ]

    stub(Alert.Mock, :fetch, fn _ -> {:ok, []} end)
    stub(Departure.Mock, :fetch, fn _, _ -> {:ok, []} end)
    stub(Screens.Headways.Mock, :get, fn _, _ -> nil end)
    stub(LastTrip.Mock, :last_trip_departure_times, fn _ -> [] end)
    stub(RoutePattern.Mock, :fetch, fn _ -> {:ok, patterns} end)
    stub(Schedule.Mock, :fetch, fn _, _ -> {:ok, schedules} end)

    stub(Stop.Mock, :fetch, fn %{ids: [^parent]} ->
      {:ok,
       [
         %Stop{
           id: parent,
           location_type: 1,
           child_stops: [%Stop{id: child, location_type: 0, parent_station: :unloaded}]
         }
       ]}
    end)

    departures = %Departures{
      sections: [
        %Section{
          params: %Params{
            mode: :rl,
            stop_ids: [parent],
            route_ids: ["Red", "Orange"],
            direction_id: 1
          }
        }
      ]
    }

    assert [{:ok, [%RDS.Headways{range: {10, 20}, direction_id: 1}]}] =
             RDS.get(departures, now)

    :sys.get_state(recorder)

    assert File.read!(path) == """
           stop_id,route_ids,direction_id,old_headway,new_headway
           place-pktrm,Red,1,N/A,10-20
           """
  end

  defp normalized_schedules(parent, direction, minutes) do
    for minute <- minutes do
      %Headways.Schedule{
        trip_id: "#{parent}-#{direction}-#{minute}",
        stop_id: "another-platform",
        parent_stop_id: parent,
        route_id: "Red",
        direction_id: direction,
        departure_time: DateTime.add(~U[2026-12-16 12:00:00Z], minute * 60)
      }
    end
  end
end

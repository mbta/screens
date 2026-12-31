defmodule Screens.HeadwaysV3Test do
  use ExUnit.Case

  import Mox

  alias Screens.Config.ScreenConfig
  alias Screens.HeadwaysV3
  alias Screens.Repo
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.Util
  alias ScreensConfig.Departures
  alias ScreensConfig.Departures.{Params, Section}
  alias ScreensConfig.Screen
  alias ScreensConfig.Screen.{Busway, PreFare}

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    :ok
  end

  setup :verify_on_exit!

  test "fetches shared parameters once and accepts an explicit service date" do
    params = params()
    insert_screen("PRE-101", params)
    insert_screen("PRE-102", params)
    date = ~D[2026-12-16]
    expect_schedule(params, date, [schedule("trip-1", ~U[2026-12-16 15:05:00Z])])

    assert [
             [
               %Headways.Schedule{
                 trip_id: "trip-1",
                 stop_id: "70075",
                 parent_stop_id: "place-pktrm",
                 departure_time: ~U[2026-12-16 15:05:00Z]
               }
             ]
           ] = HeadwaysV3.schedules_for_headways(date)
  end

  test "defaults to the current service date and retains DateTime support" do
    params = params()
    insert_screen("PRE-101", params)
    date = Util.service_date(DateTime.utc_now())
    expect_schedule(params, date, [])
    assert [[]] = HeadwaysV3.schedules_for_headways()

    expect_schedule(params, ~D[2026-12-15], [])
    assert [[]] = HeadwaysV3.schedules_for_headways(~U[2026-12-16 07:00:00Z])
  end

  test "provider combines service dates in the same group and reports requested coverage" do
    params = params()
    insert_screen("PRE-101", params)
    first = ~D[2026-12-16]
    second = ~D[2026-12-17]
    windows = Headways.time_windows(first) ++ Headways.time_windows(second)

    expect_schedule(params, first, [schedule("late", ~U[2026-12-17 05:30:00Z])])
    expect_schedule(params, second, [schedule("next", ~U[2026-12-17 15:00:00Z])])

    assert {:ok, %{schedules: [schedules], coverage: ^windows, version: :unknown}} =
             HeadwaysV3.load(%{service_dates: [first, second], windows: windows}, [])

    assert Enum.sort(Enum.map(schedules, & &1.trip_id)) == ["late", "next"]
  end

  test "a failed schedule fetch fails the refresh instead of reporting complete coverage" do
    params = params()
    insert_screen("PRE-101", params)
    date = ~D[2026-12-16]
    expect(Schedule.Mock, :fetch, fn _, ^date -> :error end)

    assert {:error, {:schedule_fetch_failed, ^date, ^params}} =
             HeadwaysV3.load(%{service_dates: [date], windows: Headways.time_windows(date)}, [])
  end

  test "publishes a non-pre-fare screen's headways and retains them when refresh fails" do
    params = params()
    insert_busway_screen("MUL-151", params)
    cache = Process.whereis(Headways.Runtime.Cache)
    :ok = Ecto.Adapters.SQL.Sandbox.allow(Repo, self(), cache)
    allow(Schedule.Mock, self(), cache)

    handler = "headways-test-#{System.unique_integer([:positive])}"
    test_pid = self()

    :ok =
      :telemetry.attach_many(
        handler,
        [[:headways, :refresh, :success], [:headways, :refresh, :failure]],
        fn event, _, _, pid -> send(pid, event) end,
        test_pid
      )

    on_exit(fn ->
      :telemetry.detach(handler)
      :ok = Supervisor.terminate_child(Screens.Supervisor, Headways.Runtime)
      {:ok, _} = Supervisor.restart_child(Screens.Supervisor, Headways.Runtime)
    end)

    now = DateTime.utc_now()
    local = Headways.TimeWindow.to_local(now)

    date =
      if Time.compare(DateTime.to_time(local), Headways.TimeWindow.service_boundary()) == :lt,
        do: Date.add(DateTime.to_date(local), -1),
        else: DateTime.to_date(local)

    window = Enum.find(Headways.time_windows(date), &Headways.TimeWindow.contains?(&1, now))
    departure = DateTime.add(window.start_time, 600, :second)
    next_departure = DateTime.add(departure, 600, :second)

    expect_schedule(params, date, [
      schedule("first", departure),
      schedule("second", next_departure)
    ])

    expect_schedule(params, Date.add(date, 1), [])

    assert :ok = Headways.refresh()
    assert_receive [:headways, :refresh, :success], 5_000
    query = %{parent_stop_id: "place-pktrm", direction_id: 0, route_ids: ["Red"]}
    assert {:ok, {10, 11}} = Headways.get(query, time: departure)

    expect(Schedule.Mock, :fetch, fn _, ^date -> :error end)
    assert :ok = Headways.refresh()
    assert_receive [:headways, :refresh, :failure], 5_000
    assert {:ok, {10, 11}} = Headways.get(query, time: departure)
  end

  test "provider supplies combined and per-route calculation groups" do
    params = %{params() | mode: :gl, route_ids: ["Green-B", "Green-C"]}
    insert_screen("PRE-101", params)
    date = ~D[2026-12-16]
    b = %{schedule("b", ~U[2026-12-16 15:05:00Z]) | route: %Route{id: "Green-B"}}
    c = %{schedule("c", ~U[2026-12-16 15:10:00Z]) | route: %Route{id: "Green-C"}}
    expect_schedule(params, date, [b, c])

    assert {:ok, %{schedules: groups}} =
             HeadwaysV3.load(%{service_dates: [date], windows: Headways.time_windows(date)}, [])

    assert Enum.sort(Enum.map(groups, fn group -> Enum.sort(Enum.map(group, & &1.route_id)) end)) ==
             [["Green-B"], ["Green-B", "Green-C"], ["Green-C"]]
  end

  test "provider calculates combined route sets requested by individual destinations" do
    params = %{params() | mode: :gl, route_ids: ["Green-B", "Green-C", "Green-D"]}
    insert_screen("MUL-151", params)
    date = ~D[2026-12-16]

    schedules =
      for {route, headsign} <- [
            {"Green-B", "North Station"},
            {"Green-C", "North Station"},
            {"Green-D", "Union Square"}
          ],
          minute <- [5, 15] do
        %{
          schedule("#{route}-#{minute}", DateTime.add(~U[2026-12-16 15:00:00Z], minute, :minute))
          | route: %Route{id: route},
            trip: %Trip{id: "#{route}-#{minute}", pattern_headsign: headsign}
        }
      end

    expect_schedule(params, date, schedules)

    assert {:ok, %{schedules: groups}} =
             HeadwaysV3.load(%{service_dates: [date], windows: Headways.time_windows(date)}, [])

    combined =
      Enum.find(groups, fn group ->
        group |> Enum.map(& &1.route_id) |> Enum.uniq() |> Enum.sort() ==
          ["Green-B", "Green-C"]
      end)

    assert combined
    assert {:ok, snapshots} = Headways.calculate_day(combined, date)

    assert Enum.any?(snapshots, fn snapshot ->
             snapshot.stop_id == "place-pktrm" and
               snapshot.route_ids == ["Green-B", "Green-C"] and
               match?({:ok, _}, snapshot.result)
           end)
  end

  test "assigns schedules to their actual parent when a section contains multiple stations" do
    params = %{params() | stop_ids: ["place-pktrm", "place-dwnxg"]}
    insert_screen("PRE-101", params)
    date = ~D[2026-12-16]
    first = schedule("first", ~U[2026-12-16 15:05:00Z])
    second = %{schedule("second", ~U[2026-12-16 15:10:00Z]) | stop: %Stop{id: "70076"}}
    expect_schedule(params, date, [first, second])

    expect(Stop.Mock, :fetch, fn %{ids: ids} ->
      assert Enum.sort(ids) == ["70075", "70076"]

      {:ok,
       [
         %Stop{id: "70075", parent_station: %Stop{id: "place-pktrm"}},
         %Stop{id: "70076", parent_station: %Stop{id: "place-dwnxg"}}
       ]}
    end)

    assert [schedules] = HeadwaysV3.schedules_for_headways(date)

    assert Map.new(schedules, &{&1.trip_id, &1.parent_stop_id}) ==
             %{"first" => "place-pktrm", "second" => "place-dwnxg"}
  end

  test "rejects malformed departures rather than reporting complete coverage" do
    params = %{params() | direction_id: :both}
    insert_screen("PRE-101", params)
    date = ~D[2026-12-16]
    malformed = %{schedule("trip", ~U[2026-12-16 15:05:00Z]) | id: "bad", route: nil}
    expect_schedule(params, date, [malformed])

    assert {:error, {:invalid_schedule, "bad"}} =
             HeadwaysV3.load(%{service_dates: [date], windows: Headways.time_windows(date)}, [])
  end

  test "separates directions and ignores terminal arrivals without departure times" do
    params = %{params() | direction_id: :both}
    insert_screen("PRE-101", params)
    date = ~D[2026-12-16]
    first = schedule("first", ~U[2026-12-16 15:05:00Z])
    second = %{schedule("second", ~U[2026-12-16 15:10:00Z]) | direction_id: 1}
    arrival = %{first | trip: %Trip{id: "arrival"}, departure_time: nil}
    expect_schedule(params, date, [first, second, arrival])

    assert groups = HeadwaysV3.schedules_for_headways(date)

    assert Enum.sort(Enum.map(groups, fn [entry] -> {entry.trip_id, entry.direction_id} end)) ==
             [{"first", 0}, {"second", 1}]
  end

  test "fails the provider when parent station lookup fails" do
    params = %{params() | stop_ids: ["70075"]}
    insert_screen("PRE-101", params)
    date = ~D[2026-12-16]
    expect_schedule(params, date, [])
    expect(Stop.Mock, :fetch, fn %{ids: ["70075"]} -> :error end)

    assert {:error, {:parent_station_fetch_failed, ["70075"]}} =
             HeadwaysV3.load(%{service_dates: [date], windows: Headways.time_windows(date)}, [])
  end

  test "fails the provider when requested stops are missing" do
    params = %{params() | stop_ids: ["70075"]}
    insert_screen("PRE-101", params)
    date = ~D[2026-12-16]
    expect_schedule(params, date, [])
    expect(Stop.Mock, :fetch, fn %{ids: ["70075"]} -> {:ok, []} end)

    assert {:error, {:stops_not_found, ["70075"]}} =
             HeadwaysV3.load(%{service_dates: [date], windows: Headways.time_windows(date)}, [])
  end

  defp params do
    %Params{mode: :rl, stop_ids: ["place-pktrm"], route_ids: ["Red"], direction_id: 0}
  end

  defp expect_schedule(params, date, schedules) do
    expected_params = Map.from_struct(params)
    expect(Schedule.Mock, :fetch, fn ^expected_params, ^date -> {:ok, schedules} end)
  end

  defp schedule(trip_id, time) do
    %Schedule{
      stop: %Stop{id: "70075"},
      trip: %Trip{id: trip_id},
      route: %Route{id: "Red"},
      direction_id: 0,
      departure_time: time
    }
  end

  defp insert_screen(id, params) do
    config = %Screen{
      app_id: :pre_fare_v2,
      app_params: %PreFare{
        content_summary: %ScreensConfig.ContentSummary{parent_station_id: ""},
        elevator_status: %ScreensConfig.ElevatorStatus{parent_station_id: ""},
        full_line_map: [%ScreensConfig.FullLineMap{asset_path: ""}],
        header: %ScreensConfig.Header.StopName{stop_name: ""},
        reconstructed_alert_widget: %ScreensConfig.Alerts{stop_id: ""},
        departures: %Departures{sections: [%Section{params: params}]}
      },
      device_id: "",
      name: "",
      vendor: nil
    }

    Repo.insert!(%ScreenConfig{id: id, config: config})
  end

  defp insert_busway_screen(id, params) do
    config = %Screen{
      app_id: :busway_v2,
      app_params: %Busway{
        header: %ScreensConfig.Header.StopName{stop_name: "Park Street"},
        departures: %Departures{sections: [%Section{params: params}]}
      },
      device_id: "",
      name: "",
      vendor: nil
    }

    Repo.insert!(%ScreenConfig{id: id, config: config})
  end
end

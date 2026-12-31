defmodule Screens.Headways.ScheduleProviderTest do
  use ExUnit.Case

  import Mox

  alias Screens.Config.ScreenConfig
  alias Screens.Headways.ScheduleProvider
  alias Screens.Repo
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Stops.Stop
  alias Screens.TestSupport.ScreenConfigBuilder
  alias Screens.Trips.Trip
  alias Screens.Util
  alias ScreensConfig.Departures
  alias ScreensConfig.Departures.{Params, Section}

  @date ~D[2026-12-16]

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    :ok
  end

  setup :verify_on_exit!

  test "fetches shared parameters once and accepts an explicit service date" do
    params = params()
    insert_screen("PRE-101", params)
    insert_screen("PRE-102", params)
    expect_schedule(params, @date, [schedule("trip-1", ~U[2026-12-16 15:05:00Z])])

    assert [
             [
               %Headways.Schedule{
                 trip_id: "trip-1",
                 stop_id: nil,
                 parent_stop_id: "place-pktrm",
                 departure_time: ~U[2026-12-16 15:05:00Z]
               }
             ]
           ] = ScheduleProvider.schedules_for_headways(@date)
  end

  for app_id <- [:bus_shelter_v2, :busway_v2, :dup_v2, :gl_eink_v2, :pre_fare_v2] do
    test "includes #{app_id} screens" do
      params = params()
      insert_screen("SCREEN-#{unquote(app_id)}", params, unquote(app_id))
      expect_schedule(params, @date, [schedule("trip-1", ~U[2026-12-16 15:05:00Z])])

      assert [[%Headways.Schedule{trip_id: "trip-1"}]] =
               ScheduleProvider.schedules_for_headways(@date)
    end
  end

  test "defaults to the current service date and retains DateTime support" do
    params = params()
    insert_screen("PRE-101", params)

    expect_schedule(params, Util.service_date(DateTime.utc_now()), [])
    assert [[]] = ScheduleProvider.schedules_for_headways()

    expect_schedule(params, ~D[2026-12-15], [])
    assert [[]] = ScheduleProvider.schedules_for_headways(~U[2026-12-16 07:00:00Z])
  end

  test "combines service dates in the same group and reports requested coverage" do
    params = params()
    insert_screen("PRE-101", params)
    second = ~D[2026-12-17]
    windows = Headways.time_windows(@date) ++ Headways.time_windows(second)

    expect_schedule(params, @date, [schedule("late", ~U[2026-12-17 05:30:00Z])])
    expect_schedule(params, second, [schedule("next", ~U[2026-12-17 15:00:00Z])])

    assert {:ok, %{schedules: [schedules], coverage: ^windows, version: :unknown}} =
             ScheduleProvider.load(%{service_dates: [@date, second], windows: windows}, [])

    assert Enum.sort(Enum.map(schedules, & &1.trip_id)) == ["late", "next"]
  end

  test "fails when schedule fetch fails" do
    params = params()
    insert_screen("PRE-101", params)
    expect(Schedule.Mock, :fetch, fn _, @date -> :error end)

    assert {:error, {:schedule_fetch_failed, @date, ^params}} = load_date(@date)
  end

  test "supplies combined calculation groups for multi-route sections" do
    params = %{params() | mode: :gl, route_ids: ["Green-B", "Green-C"]}
    insert_screen("PRE-101", params)
    b = %{schedule("b", ~U[2026-12-16 15:05:00Z]) | route: %Route{id: "Green-B"}}
    c = %{schedule("c", ~U[2026-12-16 15:10:00Z]) | route: %Route{id: "Green-C"}}
    expect_schedule(params, @date, [b, c])

    assert {:ok, %{schedules: [group]}} = load_date(@date)
    assert Enum.sort(Enum.map(group, & &1.route_id)) == ["Green-B", "Green-C"]
  end

  test "assigns schedules to their actual parent when a section has multiple stations" do
    params = %{params() | stop_ids: ["place-pktrm", "place-dwnxg"]}
    insert_screen("PRE-101", params)
    first = schedule("first", ~U[2026-12-16 15:05:00Z])
    second = %{schedule("second", ~U[2026-12-16 15:10:00Z]) | stop: %Stop{id: "70076"}}
    expect_schedule(params, @date, [first, second])

    expect(Stop.Mock, :fetch, fn %{ids: ids} ->
      assert Enum.sort(ids) == ["70075", "70076"]

      {:ok,
       [
         %Stop{id: "70075", parent_station: %Stop{id: "place-pktrm"}},
         %Stop{id: "70076", parent_station: %Stop{id: "place-dwnxg"}}
       ]}
    end)

    assert [schedules] = ScheduleProvider.schedules_for_headways(@date)

    assert Map.new(schedules, &{&1.trip_id, &1.parent_stop_id}) ==
             %{"first" => "place-pktrm", "second" => "place-dwnxg"}
  end

  test "rejects malformed departures" do
    params = %{params() | direction_id: :both}
    insert_screen("PRE-101", params)
    malformed = %{schedule("trip", ~U[2026-12-16 15:05:00Z]) | id: "bad", route: nil}
    expect_schedule(params, @date, [malformed])

    assert {:error, {:invalid_schedule, "bad"}} = load_date(@date)
  end

  test "separates directions and ignores terminal arrivals without departure times" do
    params = %{params() | direction_id: :both}
    insert_screen("PRE-101", params)
    first = schedule("first", ~U[2026-12-16 15:05:00Z])
    second = %{schedule("second", ~U[2026-12-16 15:10:00Z]) | direction_id: 1}
    arrival = %{first | trip: %Trip{id: "arrival"}, departure_time: nil}
    expect_schedule(params, @date, [first, second, arrival])

    assert groups = ScheduleProvider.schedules_for_headways(@date)

    assert Enum.sort(Enum.map(groups, fn [entry] -> {entry.trip_id, entry.direction_id} end)) ==
             [{"first", 0}, {"second", 1}]
  end

  @tag :capture_log
  test "fails when parent station lookup fails" do
    params = %{params() | stop_ids: ["70075"]}
    insert_screen("PRE-101", params)
    expect_schedule(params, @date, [])
    expect(Stop.Mock, :fetch, fn %{ids: ["70075"]} -> :error end)

    assert {:error, {:parent_station_fetch_failed, ["70075"]}} = load_date(@date)
  end

  test "fails when requested stops are missing" do
    params = %{params() | stop_ids: ["70075"]}
    insert_screen("PRE-101", params)
    expect_schedule(params, @date, [])
    expect(Stop.Mock, :fetch, fn %{ids: ["70075"]} -> {:ok, []} end)

    assert {:error, {:stops_not_found, ["70075"]}} = load_date(@date)
  end

  defp load_date(date) do
    ScheduleProvider.load(%{service_dates: [date], windows: Headways.time_windows(date)}, [])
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

  defp insert_screen(id, params, app_id \\ :pre_fare_v2) do
    departures = %Departures{sections: [%Section{params: params}]}
    config = ScreenConfigBuilder.screen_config(app_id, departures: departures)
    Repo.insert!(%ScreenConfig{id: id, config: config})
  end
end

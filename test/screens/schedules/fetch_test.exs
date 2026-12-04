defmodule Screens.Schedules.FetchTest do
  use ExUnit.Case, async: true

  alias Screens.Schedules.Fetch
  alias Screens.Schedules.Schedule
  alias Screens.Schedules.Store

  @include "route.line,stop,trip.route_pattern.representative_trip,trip.stops"

  test "requests the explicit service date and preserves filters and includes" do
    params = %{
      stop_ids: ["70001", "70003"],
      route_ids: ["Orange"],
      direction_id: 1,
      mode: :ol,
      sort: "departure_time",
      date: ~D[2000-01-01],
      include: ["predictions"]
    }

    request = fn "schedules", encoded, "modified" ->
      assert encoded == %{
               "filter[date]" => "2024-10-11",
               "filter[stop]" => "70001,70003",
               "filter[route]" => "Orange",
               "filter[direction_id]" => 1,
               "filter[route_type]" => 1,
               "sort" => "departure_time",
               "include" => @include
             }

      {:ok, %{"data" => []}, nil}
    end

    assert {:ok, [], nil} = Fetch.fetch(params, ~D[2024-10-11], "modified", request)
  end

  test "parses schedules, keeping past departures" do
    request = fn "schedules", _, nil -> {:ok, response(), "modified"} end

    assert {:ok, [%Schedule{} = schedule, %Schedule{} = arrival_only], "modified"} =
             Fetch.fetch(%{}, ~D[2024-10-11], nil, request)

    assert schedule.id == "departure"
    assert schedule.departure_time == ~U[2024-10-12 05:00:00Z]
    assert schedule.arrival_time == ~U[2024-10-12 04:59:00Z]
    assert schedule.stop.id == "platform"
    assert schedule.track_number == "1"
    assert schedule.direction_id == 1

    assert arrival_only.id == "arrival-only"
    assert arrival_only.departure_time == nil
    assert arrival_only.arrival_time == ~U[2024-10-12 04:59:00Z]
  end

  test "normalizes request failures to an error result" do
    for failure <- [{:error, :unavailable}, :error] do
      assert :error = Fetch.fetch(%{}, ~D[2024-10-11], nil, fn _, _, _ -> failure end)
    end
  end

  test "Schedule.fetch/2 reads parsed datasets without an API request" do
    stop_id = inspect(make_ref())
    params = %{stop_ids: [stop_id]}
    date = ~D[2024-10-11]

    {:ok, schedules, nil} =
      Fetch.fetch(params, date, nil, fn _, _, _ -> {:ok, response(), nil} end)

    assert {:ok, _} =
             Store.fetch_dataset(params, date, fetch_fn: fn _, _, _ -> {:ok, schedules, nil} end)

    on_exit(fn -> Store.Cache.delete(Store.key(params, date)) end)

    assert {:ok, [%Schedule{id: "departure"}, %Schedule{id: "arrival-only"}]} =
             Schedule.fetch(params, date)
  end

  @tag :capture_log
  test "Schedule.fetch/2 returns retained schedules when revalidation fails" do
    params = %{stop_ids: [inspect(make_ref())]}
    date = ~D[2024-10-11]
    schedules = [%Schedule{id: "stale-departure"}]

    assert {:ok, _} =
             Store.fetch_dataset(params, date,
               now: ~U[2024-10-11 12:00:00Z],
               fetch_fn: fn _, _, _ -> {:ok, schedules, nil} end
             )

    on_exit(fn -> Store.Cache.delete(Store.key(params, date)) end)
    assert {:ok, ^schedules} = Schedule.fetch(params, date)
  end

  test "accepts conditional revalidation only with a prior validator" do
    request = fn _, _, _ -> :not_modified end
    assert :not_modified = Fetch.fetch(%{}, ~D[2024-10-11], "modified", request)
    assert :error = Fetch.fetch(%{}, ~D[2024-10-11], nil, request)
  end

  @tag :capture_log
  test "malformed responses are acquisition errors" do
    request = fn _, _, _ -> {:ok, %{"data" => [%{"type" => "schedule"}]}, nil} end
    assert :error = Fetch.fetch(%{}, ~D[2024-10-11], nil, request)
  end

  defp response do
    %{
      "data" => [
        schedule_resource("departure", "2024-10-12T01:00:00-04:00"),
        schedule_resource("arrival-only", nil)
      ],
      "included" => [
        %{
          "type" => "stop",
          "id" => "platform",
          "attributes" => %{
            "name" => "Platform",
            "location_type" => 0,
            "platform_code" => "1",
            "platform_name" => nil,
            "vehicle_type" => 1
          },
          "relationships" => %{}
        }
      ]
    }
  end

  defp schedule_resource(id, departure_time) do
    %{
      "type" => "schedule",
      "id" => id,
      "attributes" => %{
        "arrival_time" => "2024-10-12T00:59:00-04:00",
        "departure_time" => departure_time,
        "stop_headsign" => nil,
        "direction_id" => 1
      },
      "relationships" => %{
        "stop" => %{"data" => %{"type" => "stop", "id" => "platform"}},
        "trip" => %{"data" => nil},
        "route" => %{"data" => nil}
      }
    }
  end
end

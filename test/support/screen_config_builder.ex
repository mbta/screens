defmodule Screens.TestSupport.ScreenConfigBuilder do
  @moduledoc """
  Helpers for building screen config fixtures in tests.

  Provides screen structs and JSON payloads for Postgres-backed configuration tests.
  """

  alias ScreensConfig.Departures
  alias ScreensConfig.Screen
  alias ScreensConfig.Screen.Dup

  def screen_config_json(app_id), do: app_id |> screen_config() |> Screen.to_json()

  def screen_config(app_id, opts \\ []) do
    screen =
      %{
        "app_id" => Atom.to_string(app_id),
        "app_params" => minimal_app_params(app_id),
        "device_id" => Keyword.get(opts, :device_id, "test-device"),
        "name" => Keyword.get(opts, :name, "test-screen"),
        "vendor" => opts |> Keyword.get(:vendor, :gds) |> Atom.to_string()
      }
      |> Screen.from_json()

    case Keyword.fetch(opts, :departures) do
      {:ok, %Departures{} = departures} -> put_departures(screen, departures)
      :error -> screen
    end
  end

  defp put_departures(%Screen{app_params: %Dup{} = app_params} = screen, departures) do
    %{screen | app_params: %{app_params | primary_departures: departures}}
  end

  defp put_departures(%Screen{app_params: app_params} = screen, departures) do
    %{screen | app_params: %{app_params | departures: departures}}
  end

  defp minimal_app_params(:bus_eink_v2) do
    %{
      "alerts" => %{"stop_ids" => ["place-test"]},
      "departures" => %{"sections" => []},
      "footer" => %{"stop_id" => "place-test"},
      "header" => %{"stop_name" => "Test Stop"}
    }
  end

  defp minimal_app_params(:bus_shelter_v2) do
    %{
      "alerts" => %{"stop_id" => "place-test"},
      "departures" => %{"sections" => []},
      "header" => %{"stop_name" => "Test Stop"},
      "footer" => %{"stop_id" => "place-test"}
    }
  end

  defp minimal_app_params(:busway_v2) do
    %{
      "header" => %{"stop_name" => "Test Stop"},
      "departures" => %{"sections" => []}
    }
  end

  defp minimal_app_params(:dup_v2) do
    %{
      "header" => %{"stop_name" => "Test Stop"},
      "primary_departures" => %{"sections" => []},
      "secondary_departures" => %{"sections" => []},
      "alerts" => %{"stop_id" => "place-test"}
    }
  end

  defp minimal_app_params(:gl_eink_v2) do
    %{
      "alerts" => %{"stop_id" => ["place-test"]},
      "departures" => %{"sections" => []},
      "footer" => %{"stop_id" => "place-test"},
      "header" => %{"route_id" => "Green-B", "direction_id" => 0},
      "line_map" => %{
        "stop_id" => "place-test",
        "station_id" => "place-test",
        "direction_id" => 0,
        "route_id" => "Green-B"
      }
    }
  end

  defp minimal_app_params(:pre_fare_v2) do
    %{
      "content_summary" => %{"parent_station_id" => ""},
      "elevator_status" => %{"parent_station_id" => ""},
      "full_line_map" => [%{"asset_path" => ""}],
      "header" => %{"stop_name" => "Test Stop"},
      "reconstructed_alert_widget" => %{"stop_id" => ""},
      "departures" => %{"sections" => []}
    }
  end

  def normalize_json(map), do: map |> Jason.encode!() |> Jason.decode!()
end

defmodule Screens.HeadwaysV3 do
  @moduledoc false

  import Screens.Inject

  require Logger

  alias Screens.Config.ScreenConfig
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.ScreenConfigs
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.Util

  alias ScreensConfig.Departures
  alias ScreensConfig.Departures.{Params, Section}
  alias ScreensConfig.Screen
  alias ScreensConfig.Screen.{BusEink, BusShelter, Busway, Dup, GlEink, PreFare}

  @schedule injected(Schedule)
  @stop injected(Stop)

  # Modes that don't support headways
  @excluded_modes [:bus, :cr, :ferry]

  @type stop_route_combo_raw :: {[String.t()], [String.t()], 0 | 1 | :both, [Schedule.t()]}
  @type stop_route_combo :: {[String.t()], [String.t()], 0 | 1, [Schedule.t()]}

  @doc "Returns schedules for which we must calculate headways, grouped by stop/route combinations."
  @spec schedules_for_headways(Date.t() | DateTime.t()) ::
          [[Headways.Schedule.t()]] | {:error, term()}
  def schedules_for_headways(date_or_now \\ DateTime.utc_now())

  def schedules_for_headways(%DateTime{} = now),
    do: schedules_for_headways(Util.service_date(now))

  def schedules_for_headways(%Date{} = service_date) do
    schedules_for_dates([service_date])
  end

  @behaviour Headways.ScheduleProvider

  @impl true
  def load(%{service_dates: service_dates, windows: windows}, _opts) do
    case schedules_for_dates(service_dates) do
      {:error, _reason} = error ->
        error

      schedules ->
        IO.inspect(Enum.count(schedules), label: "Schedules Count")
        {:ok, %{schedules: schedules, coverage: windows, version: :unknown}}
    end
  end

  defp schedules_for_dates(service_dates) do
    case get_combos_for_dates(service_dates) do
      {:error, _reason} = error ->
        error

      combos ->
        Enum.reduce_while(combos, [], fn {stop_ids, _route_ids, _direction_id, schedules}, acc ->
          case convert_schedules(schedules, stop_ids) do
            {:ok, converted} ->
              groups = calculation_groups(schedules, converted)

              if stop_ids == ["place-wtcst"],
                do: IO.inspect(groups, label: "Calculation Groups for place-wtcst")

              {:cont, groups ++ acc}

            {:error, _reason} = error ->
              {:halt, error}
          end
        end)
    end
  end

  defp calculation_groups(schedules, converted) do
    # route_sets =
    #   schedules
    #   |> Enum.flat_map(fn
    #     %Schedule{
    #       departure_time: %DateTime{},
    #       stop: %Stop{id: stop_id},
    #       route: %Route{id: route_id, line: line},
    #       trip: %Trip{} = trip
    #     } ->
    #       [{{stop_id, line, Trip.representative_headsign(trip)}, route_id}]

    #     _ ->
    #       []
    #   end)
    #   |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    #   |> Map.values()
    #   |> Enum.map(&MapSet.new/1)
    #   |> Enum.uniq()

    # # route_groups =
    # #   Enum.map(route_sets, fn route_ids ->
    # #     Enum.filter(converted, &MapSet.member?(route_ids, &1.route_id))
    # #   end)

    [converted]
    |> Enum.uniq()
  end

  defp convert_schedules(schedules, stop_ids) do
    Enum.reduce_while(schedules, {:ok, []}, fn schedule, {:ok, acc} ->
      case convert_to_headways_schedule(schedule, stop_ids) do
        {:ok, converted} -> {:cont, {:ok, [converted | acc]}}
        :skip -> {:cont, {:ok, acc}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  # Schedules without a departure time (e.g. arrivals at a terminal) are dropped.
  @spec convert_to_headways_schedule(Schedule.t(), [Stop.id()]) ::
          {:ok, Headways.Schedule.t()} | :skip | {:error, term()}
  defp convert_to_headways_schedule(
         %Schedule{
           stop: %Stop{id: stop_id, parent_station: parent_station},
           trip: %Trip{id: trip_id},
           route: %Route{id: route_id},
           direction_id: direction_id,
           departure_time: %DateTime{} = departure_time
         },
         stop_ids
       )
       when is_binary(stop_id) and is_binary(trip_id) and is_binary(route_id) and
              direction_id in [0, 1] do
    parent_stop_id =
      case parent_station do
        %Stop{id: parent_id} ->
          parent_id

        _ ->
          case stop_ids do
            ["place-" <> _ = parent_id] -> parent_id
            _ -> nil
          end
      end

    {:ok,
     %Headways.Schedule{
       trip_id: trip_id,
       stop_id: nil,
       parent_stop_id: parent_stop_id,
       route_id: route_id,
       direction_id: direction_id,
       departure_time: departure_time
     }}
  end

  defp convert_to_headways_schedule(%Schedule{departure_time: nil}, _stop_ids), do: :skip

  defp convert_to_headways_schedule(%Schedule{id: id}, _stop_ids),
    do: {:error, {:invalid_schedule, id}}

  @spec get_all_stop_route_combos_from_configs(Date.t()) ::
          [stop_route_combo()] | {:error, term()}
  def get_all_stop_route_combos_from_configs(
        service_date \\ Util.service_date(DateTime.utc_now())
      ) do
    get_combos_for_dates([service_date])
  end

  defp get_combos_for_dates(service_dates) do
    with {:ok, combos} <-
           ScreenConfigs.all()
           |> Enum.flat_map(&departures_sections/1)
           |> extract_unique_params()
           |> fetch_schedules_in_parallel(service_dates),
         {:ok, parent_ids} <- fetch_parent_station_ids(stop_ids_for_normalization(combos)) do
      combos
      |> Enum.flat_map(&expand_bidirectional/1)
      |> Enum.map(fn {stop_ids, route_ids, direction_id, schedules} ->
        normalized_stops =
          stop_ids
          |> Enum.map(&Map.get(parent_ids, &1, &1))
          |> Enum.uniq()

        schedules =
          Enum.map(schedules, fn
            %Schedule{stop: %Stop{id: id} = stop} = schedule ->
              case Map.fetch(parent_ids, id) do
                {:ok, parent_id} ->
                  %{schedule | stop: %{stop | parent_station: %Stop{id: parent_id}}}

                :error ->
                  schedule
              end

            schedule ->
              schedule
          end)

        {normalized_stops, route_ids, direction_id, schedules}
      end)
      |> Enum.uniq()
    end
  end

  defp stop_ids_for_normalization(combos) do
    Enum.flat_map(combos, fn {stop_ids, _route_ids, _direction_id, schedules} ->
      if length(Enum.uniq(stop_ids)) > 1 do
        stop_ids ++
          for %Schedule{stop: %Stop{id: id}} <- schedules, is_binary(id), do: id
      else
        stop_ids
      end
    end)
  end

  @spec extract_unique_params([Section.t()]) :: [Params.t()]
  defp extract_unique_params(sections) do
    sections
    |> Enum.flat_map(fn
      %Section{params: %Params{mode: mode} = params} when mode not in @excluded_modes ->
        [params]

      _ ->
        []
    end)
    |> Enum.uniq()
  end

  @spec fetch_schedules_in_parallel([Params.t()], [Date.t()]) ::
          {:ok, [stop_route_combo_raw()]} | {:error, term()}
  defp fetch_schedules_in_parallel(params_list, service_dates) do
    params_list
    |> Task.async_stream(
      &fetch_section_combo_schedules(&1, service_dates),
      max_concurrency: 10,
      ordered: false,
      timeout: :timer.minutes(1),
      on_timeout: :kill_task
    )
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, {:ok, combo}}, {:ok, combos} ->
        {:cont, {:ok, [combo | combos]}}

      {:ok, {:error, reason}}, _acc ->
        {:halt, {:error, reason}}

      {:exit, reason}, _acc ->
        {:halt, {:error, {:schedule_fetch_task_exited, reason}}}
    end)
  end

  @spec fetch_section_combo_schedules(Params.t(), [Date.t()]) ::
          {:ok, stop_route_combo_raw()} | {:error, term()}
  defp fetch_section_combo_schedules(
         %Params{
           stop_ids: stop_ids,
           route_ids: route_ids,
           direction_id: direction_id
         } = params,
         service_dates
       ) do
    # We want to fetch schedules based on a screen's departure params because that's
    # how we fetch and cache the schedules throughout the application
    service_dates
    |> Enum.reduce_while({:ok, []}, fn service_date, {:ok, acc} ->
      case @schedule.fetch(Map.from_struct(params), service_date) do
        {:ok, schedules} -> {:cont, {:ok, schedules ++ acc}}
        :error -> {:halt, {:error, {:schedule_fetch_failed, service_date, params}}}
      end
    end)
    |> case do
      {:ok, schedules} -> {:ok, {stop_ids, route_ids, direction_id, schedules}}
      error -> error
    end
  end

  # Expands departure sections that handle both directions into separate entries for each direction
  @spec expand_bidirectional(stop_route_combo_raw()) :: [stop_route_combo()]
  defp expand_bidirectional({stop_ids, _route_ids, :both, schedules}) do
    schedules
    |> Enum.group_by(& &1.direction_id)
    |> Enum.map(fn {direction_id, direction_schedules} ->
      direction_route_ids =
        direction_schedules
        |> Enum.flat_map(fn
          %Schedule{route: %Route{id: id}} when is_binary(id) -> [id]
          _ -> []
        end)
        |> Enum.uniq()

      {stop_ids, direction_route_ids, direction_id, direction_schedules}
    end)
  end

  defp expand_bidirectional(combo), do: [combo]

  # Returns a map of child stop ID => parent station ID for any given stop IDs that are not
  # already parent stations. Stops without a parent station are omitted from the map.
  @spec fetch_parent_station_ids([String.t()]) ::
          {:ok, %{optional(String.t()) => String.t()}} | {:error, term()}
  defp fetch_parent_station_ids(stop_ids) do
    case stop_ids |> Enum.reject(&String.starts_with?(&1, "place-")) |> Enum.uniq() do
      [] ->
        {:ok, %{}}

      child_ids ->
        case @stop.fetch(%{ids: child_ids}) do
          {:ok, stops} ->
            found_ids = MapSet.new(stops, & &1.id)
            missing_ids = Enum.reject(child_ids, &MapSet.member?(found_ids, &1))

            if missing_ids == [] do
              parent_ids =
                for %Stop{id: id, parent_station: %Stop{id: parent_id}} <- stops,
                    into: %{},
                    do: {id, parent_id}

              {:ok, parent_ids}
            else
              {:error, {:stops_not_found, missing_ids}}
            end

          :error ->
            Logger.warning(
              "#{__MODULE__} failed to fetch parent stations stop_ids=#{inspect(child_ids)}"
            )

            {:error, {:parent_station_fetch_failed, child_ids}}
        end
    end
  end

  # Extracts departures sections for every different screen type
  @spec departures_sections(ScreenConfig.t()) :: [Section.t()]
  defp departures_sections(%ScreenConfig{config: %Screen{app_params: app_params}}) do
    app_params
    |> departures_configs()
    |> Enum.flat_map(fn
      %Departures{sections: sections} -> sections
      nil -> []
    end)
  end

  defp departures_configs(%Dup{primary_departures: primary, secondary_departures: secondary}),
    do: [primary, secondary]

  defp departures_configs(%Busway{departures: departures, secondary_departures: secondary}),
    do: [departures, secondary]

  defp departures_configs(%module{departures: departures})
       when module in [BusEink, BusShelter, GlEink, PreFare],
       do: [departures]
end

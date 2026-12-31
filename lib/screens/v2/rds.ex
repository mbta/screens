defmodule Screens.V2.RDS do
  @moduledoc """
  Real-time Destination State. Represents a "destination" a rider could reach (ordinarily or
  currently) by taking a line from a stop, and the "state" of that destination, in the form of
  departure countdowns, a headway estimate, a message that service has ended for the day, etc.
  These states are then potentially rolled up into items which are passed to the consumer.

  Conceptually, screen configuration is translated into a set of "destinations", each of which is
  assigned a "state", containing all the data required to present it. These can then be translated
  into widgets by screen-specific code.
  """

  import Screens.Inject

  require Screens.Alerts.Alert

  alias Headways, as: HeadwaysLib

  alias Screens.Alerts.Alert
  alias Screens.Alerts.AlertLocation
  alias Screens.Headsigns.Headsign
  alias Screens.HeadwaysComparison
  alias Screens.Headways, as: Headway
  alias Screens.LastTrip.LastTrip
  alias Screens.Lines.Line
  alias Screens.Report
  alias Screens.RoutePatterns.RoutePattern
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.Util

  alias Screens.V2.Departure
  alias Screens.V2.RDS

  alias ScreensConfig.Departures
  alias ScreensConfig.Departures.{Mode, Params, Section}

  alias __MODULE__.{Countdowns, FirstTrip, Headways, NoService, ServiceEnded, ImpactedByAlert}

  @type item ::
          NoService.t()
          | Countdowns.t()
          | FirstTrip.t()
          | ServiceEnded.t()
          | Headways.t()
          | ImpactedByAlert.t()

  @enforce_keys ~w[data]a
  defstruct @enforce_keys

  @type data :: {:ok, [item()]} | :error
  @type destination_key :: {Stop.id(), Line.id(), String.t()}
  @type destination :: {Stop.t(), Line.t(), String.t()}
  @type destination_alert_map :: %{
          optional(destination()) => {Alert.t(), AlertLocation.t()}
        }

  @typep scheduled_service_state :: :after | :before | :none | :within

  @red_trunk [70_061..70_061, 70_063..70_084]
             |> Enum.flat_map(& &1)
             |> Enum.map(&Integer.to_string(&1))
  @last_trip_buffer_seconds 3

  defmodule NoService do
    @moduledoc """
    The state that represents when a given destination
    has no relevant live data (alerts or predictions)
    and no scheduled departures for the day.
    """
    @type t :: %__MODULE__{
            direction_id: Trip.direction() | nil,
            displayed_headsign: String.t() | nil,
            destinations: [Screens.V2.RDS.destination()],
            routes: [Route.t()]
          }
    defstruct ~w[direction_id displayed_headsign destinations routes]a
  end

  defmodule Countdowns do
    @moduledoc """
    State when there is upcoming service to a destination
    and/or alerts which affect service to the destination.
    """
    @type t :: %__MODULE__{
            destinations: [Screens.V2.RDS.destination()],
            departures: [Departure.t(), ...]
          }
    defstruct ~w[destinations departures]a
  end

  defmodule FirstTrip do
    @moduledoc """
    State when we are in a new service day and are
    showing the first scheduled trip of the day for a
    given destination.
    """
    @type t :: %__MODULE__{
            destinations: [Screens.V2.RDS.destination()],
            first_schedule: Schedule.t()
          }
    defstruct ~w[destinations first_schedule]a
  end

  defmodule ServiceEnded do
    @moduledoc """
    State for after the end of the last scheduled departure
    or if we observe a departure that is the Last Trip of the Day.
    If last_schedule is nil, it means that we have consolidated
    all of the `ServiceEnded` states into one item.
    """
    @type t :: %__MODULE__{
            displayed_headsign: String.t(),
            destinations: [Screens.V2.RDS.destination()],
            last_schedule: Schedule.t() | nil,
            routes: [Route.t()]
          }
    defstruct ~w[displayed_headsign destinations last_schedule routes]a
  end

  defmodule Headways do
    @moduledoc """
    State for if we're in an active period, but we have no predictions
    and there are no alerts associated with the destination.

    Shows an every “X-Y” minutes message.
    """
    @type t :: %__MODULE__{
            direction_id: Trip.direction() | nil,
            displayed_headsign: String.t(),
            destinations: [Screens.V2.RDS.destination()],
            routes: [Route.t()]
          }
    defstruct ~w[direction_id displayed_headsign destinations range routes]a
  end

  defmodule ImpactedByAlert do
    @moduledoc """
    State for if we have an active alert for the particular destination.
    """
    @type t :: %__MODULE__{
            alert: Alert.t(),
            destinations: [Screens.V2.RDS.destination()],
            direction_id: Trip.direction() | nil,
            displayed_headsign: String.t(),
            location: :inside,
            mode: Mode.t() | nil,
            routes: [Route.t()]
          }
    defstruct ~w[alert destinations direction_id displayed_headsign location mode routes]a
  end

  @alert injected(Alert)
  @departure injected(Departure)
  @headways injected(Headway)
  @route_pattern injected(RoutePattern)
  @schedule injected(Schedule)
  @stop injected(Stop)
  @last_trip injected(LastTrip)

  @max_departure_minutes 120

  @doc """
  Generates destinations from departures widget configuration.

  Produces a list of destinations for each configured `Section`, in the same order the sections
  occur in the config.

  ⚠️ Enforces that every section's params contains at least one ID in `stop_ids`.
  """
  @callback get(Departures.t()) :: [data()]
  @callback get(Departures.t(), DateTime.t()) :: [data()]
  def get(%Departures{sections: sections}, now \\ DateTime.utc_now()),
    do:
      sections
      |> Task.async_stream(&from_section(&1, now), timeout: 15_000)
      |> Enum.map(fn
        {:ok, result} ->
          result

        {:exit, reason} ->
          Report.warning("rds_async_section_error", [reason])
          :error
      end)

  @spec from_section(Section.t(), DateTime.t()) :: data()
  defp from_section(%Section{params: nil}, _now), do: {:ok, []}

  defp from_section(%Section{params: %Params{stop_ids: stop_ids, mode: mode} = params}, now)
       when stop_ids != [] do
    with params_struct <- Map.from_struct(params),
         {:ok, typical_patterns} <- fetch_route_patterns(params_struct, mode),
         {:ok, child_stops} <- fetch_child_stops(stop_ids),
         {:ok, schedules} <- @schedule.fetch(params_struct, Util.service_date(now)),
         {:ok, alerts} <- fetch_relevant_alerts(stop_ids, now),
         {:ok, departures} <-
           params_struct |> @departure.fetch(now: now, include_scheduled_cancelled?: true) do
      case create_routes_for_section(departures, schedules, typical_patterns, params) do
        [_ | _] = routes_for_section ->
          create_section_rds(
            departures,
            schedules,
            typical_patterns,
            child_stops,
            routes_for_section,
            alerts,
            params,
            now
          )

        [] ->
          Logster.info(["rds_no_section_routes", inspect(params)])
          {:ok, []}
      end
    end
  end

  @spec fetch_route_patterns(Params.t(), Mode.t()) :: {:ok, [RoutePattern.t()]} | :error
  defp fetch_route_patterns(params, :cr) do
    # Canonical CR routes can be infrequent for some destinations so typicality isn't reliable.
    params |> Map.put(:canonical?, true) |> @route_pattern.fetch()
  end

  defp fetch_route_patterns(params, _mode) do
    # Not all bus or ferry routes have a canonical pattern, so filter by typicality 1.
    params |> Map.put(:typicality, 1) |> @route_pattern.fetch()
  end

  @spec fetch_child_stops([Stop.id()]) :: {:ok, [Stop.t()]} | :error
  defp fetch_child_stops(stop_ids) do
    with {:ok, stops} <- @stop.fetch(%{ids: stop_ids}) do
      stops_by_id = Map.new(stops, fn %Stop{id: id} = stop -> {id, stop} end)

      child_stops =
        stop_ids
        |> Enum.map(&stops_by_id[&1])
        |> Enum.flat_map(fn
          %Stop{location_type: 0} = stop ->
            [stop]

          %Stop{id: parent_id, child_stops: stops} when is_list(stops) ->
            Enum.map(stops, &%{&1 | parent_station: %Stop{id: parent_id}})

          # stop ID in screen configuration does not exist; drop it
          nil ->
            []
        end)

      {:ok, child_stops}
    end
  end

  @spec create_section_rds(
          [Departure.t()],
          [Schedule.t()],
          [RoutePattern.t()],
          [Stop.t()],
          [Route.t()],
          [Alert.t()],
          Params.t(),
          DateTime.t()
        ) :: data()
  defp create_section_rds(
         departures,
         schedules,
         typical_patterns,
         child_stops,
         routes_for_section,
         alerts,
         %Params{mode: mode} = params,
         now
       ) do
    departures_by_destination = group_by_destination(departures)
    schedules_by_destination = group_by_destination(schedules)

    destinations =
      (tuples_from_departures(departures, now) ++
         tuples_from_patterns(typical_patterns, child_stops))
      |> Enum.uniq_by(fn {stop, line, headsign} -> {stop.id, line.id, headsign} end)

    destination_alerts = alerts_for_destinations(destinations, alerts, typical_patterns, mode)

    parent_stop_ids =
      Map.new(child_stops, fn
        %Stop{id: id, parent_station: %Stop{id: parent_id}} -> {id, parent_id}
        %Stop{id: id} -> {id, nil}
      end)

    items =
      destinations
      |> Enum.map(fn destination ->
        key = to_destination_key(destination)

        destination_state(
          destination,
          Map.get(departures_by_destination, key, []),
          Map.get(schedules_by_destination, key, []),
          routes_for_section,
          last_trip_departed?(key, now),
          destination_alerts,
          parent_stop_ids,
          params,
          now
        )
      end)
      |> Enum.reject(&is_nil(&1))
      |> maybe_combine_states()

    {:ok, items}
  end

  @spec tuples_from_departures([Departure.t()], DateTime.t()) :: [destination()]
  defp tuples_from_departures(departures, now) do
    departures
    |> Enum.filter(&(DateTime.diff(Departure.time(&1), now, :minute) <= @max_departure_minutes))
    |> Enum.map(&departure_destination(&1))
  end

  @spec tuples_from_patterns([RoutePattern.t()], [Stop.id()]) :: [destination()]
  defp tuples_from_patterns(route_patterns, child_stops) do
    stop_ids = child_stops |> List.flatten() |> Enum.map(& &1.id) |> MapSet.new()

    Enum.flat_map(
      route_patterns,
      fn %RoutePattern{headsign: headsign, route: %Route{line: line}, stops: stops} ->
        stops
        |> Enum.drop(-1)
        |> Enum.filter(&(&1.id in stop_ids))
        |> Enum.map(fn stop -> {stop, line, headsign} end)
      end
    )
  end

  @spec destination_state(
          destination(),
          [Departure.t()],
          [Schedule.t()],
          [Route.t()],
          boolean(),
          destination_alert_map(),
          %{optional(Stop.id()) => Stop.id() | nil},
          Params.t(),
          DateTime.t()
        ) :: item() | nil
  defp destination_state(
         {%Stop{id: stop_id} = stop, _line, headsign} = destination,
         departures,
         schedules,
         routes_for_section,
         last_trip_departed?,
         destination_alerts,
         parent_stop_ids,
         %Params{mode: mode, direction_id: param_direction_id},
         now
       ) do
    {first_schedule, last_schedule} =
      schedules
      |> Enum.sort_by(&Schedule.time(&1), DateTime)
      |> then(&{List.first(&1), List.last(&1)})

    direction_id =
      cond do
        first_schedule != nil ->
          Schedule.direction_id(first_schedule)

        last_schedule != nil ->
          Schedule.direction_id(last_schedule)

        true ->
          case param_direction_id do
            :both ->
              nil

            _ ->
              if is_binary(param_direction_id) do
                param_direction_id
                |> Integer.parse()
                |> elem(0)
              else
                param_direction_id
              end
          end
      end

    parent_stop_id =
      Map.get(parent_stop_ids, stop_id) ||
        case stop.parent_station do
          %Stop{id: id} -> id
          _ -> nil
        end

    route_ids =
      destination_route_ids(schedules, departures, direction_id)

    headways =
      if is_binary(parent_stop_id) and direction_id in [0, 1] and route_ids != [] do
        query = %{
          parent_stop_id: parent_stop_id,
          direction_id: direction_id,
          route_ids: route_ids
        }

        case HeadwaysLib.get(query, time: now) do
          {:ok, headways} -> headways
          {:stale, headways} -> headways
          {:error, _} -> nil
        end
      end

    if is_binary(parent_stop_id) and direction_id in [0, 1] and route_ids != [] do
      old_headways = @headways.get(stop_id, now)

      if parent_stop_id == "place-wtcst" do
        IO.inspect(route_ids)
        IO.inspect(destination, label: "Destination")
        IO.inspect({old_headways, headways}, label: "Headways comparison for place-wtcst")
      end

      HeadwaysComparison.record(parent_stop_id, route_ids, direction_id, old_headways, headways)
    end

    # IO.inspect(headways,
    #   label:
    #     "Headways for stop #{inspect(%{parent_stop_id: parent_stop_id, direction_id: direction_id, route_ids: route_ids})}"
    # )

    impacted_by_alert? = Map.has_key?(destination_alerts, destination)

    presented_departures =
      Enum.filter(
        departures,
        &presented_departure?(&1, not is_nil(headways), impacted_by_alert?, mode)
      )

    service_state =
      scheduled_service_state(first_schedule, last_schedule, headways, last_trip_departed?, now)

    cond do
      presented_departures != [] ->
        %Countdowns{destinations: [destination], departures: presented_departures}

      impacted_by_alert? ->
        {alert, location} = Map.get(destination_alerts, destination)

        if supports_alert?(alert, location, mode) do
          routes_for_alert = AlertLocation.routes_for_alert(alert, routes_for_section)

          %ImpactedByAlert{
            alert: alert,
            destinations: [destination],
            displayed_headsign: headsign,
            direction_id: direction_id,
            location: location,
            mode: mode,
            routes:
              if routes_for_alert == [] do
                routes_for_section
              else
                routes_for_alert
              end
          }
        else
          nil
        end

      departures == [] and service_state == :none ->
        %NoService{
          destinations: [destination],
          routes: routes_for_section,
          direction_id: direction_id
        }

      departures == [] and service_state == :after ->
        %Schedule{route: route} = last_schedule

        %ServiceEnded{
          destinations: [destination],
          displayed_headsign: headsign,
          last_schedule: last_schedule,
          routes: [route]
        }

      service_state == :before ->
        %FirstTrip{destinations: [destination], first_schedule: first_schedule}

      not (is_nil(headways) or is_nil(first_schedule)) ->
        headways_item(destination, headways, first_schedule)

      true ->
        nil
    end
  end

  defp destination_route_ids(schedules, departures, direction_id) do
    schedules
    |> Enum.filter(&(Schedule.direction_id(&1) == direction_id))
    |> Enum.flat_map(fn
      %Schedule{route: %Route{id: id}} when is_binary(id) -> [id]
      _ -> []
    end)
    |> case do
      [] ->
        departures
        |> Enum.filter(&(Departure.direction_id(&1) in [direction_id, nil]))
        |> Enum.flat_map(fn departure ->
          case Departure.route(departure) do
            %Route{id: id} when is_binary(id) -> [id]
            _ -> []
          end
        end)

      ids ->
        ids
    end
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp presented_departure?(
         %Departure{prediction: prediction} = departure,
         headways?,
         alert?,
         mode
       ) do
    cond do
      is_nil(prediction) -> not headways? and not alert?
      Departure.cancelled?(departure) -> not headways? and mode != :bus
      true -> true
    end
  end

  defp headways_item(
         {_stop, _line, headsign} = destination,
         headways,
         %Schedule{
           route: route,
           trip: %Trip{direction_id: direction_id}
         }
       ) do
    %Headways{
      destinations: [destination],
      routes: [route],
      displayed_headsign: headsign,
      direction_id: direction_id,
      range: headways
    }
  end

  @spec maybe_combine_states([item()]) :: [item()]
  defp maybe_combine_states([]), do: []

  defp maybe_combine_states([single_state]), do: [single_state]

  defp maybe_combine_states(states) do
    case section_state(states) do
      :alert ->
        combine_alert_states_for_section(states)

      :no_service ->
        combine_no_service_states_for_section(states)

      :service_ended ->
        combine_service_ended_states_for_section(states)

      :headways ->
        combine_headway_states_for_section(states)

      :normal ->
        grouped_rds =
          Enum.group_by(states, fn
            %ImpactedByAlert{} -> :alert
            %Headways{} -> :headways
            %Countdowns{} -> :countdowns
            _ -> :other
          end)

        alert_states = grouped_rds |> Map.get(:alert, []) |> combine_alert_states_for_section()

        other_states = Map.get(grouped_rds, :other, [])
        countdowns_states = Map.get(grouped_rds, :countdowns, [])

        lines_in_other_states =
          (other_states ++ countdowns_states)
          |> Enum.flat_map(&extract_line_direction_pairs/1)
          |> MapSet.new()

        headway_states =
          grouped_rds
          |> Map.get(:headways, [])
          |> maybe_combine_headway_states(lines_in_other_states)

        alert_states ++ countdowns_states ++ headway_states ++ other_states
    end
  end

  @spec combine_alert_states_for_section([RDS.ImpactedByAlert.t()]) :: [RDS.ImpactedByAlert.t()]
  defp combine_alert_states_for_section(states) do
    states
    |> Enum.group_by(fn %ImpactedByAlert{alert: %Alert{id: id}} -> id end)
    |> Enum.flat_map(fn {_id, states} ->
      case states do
        [state] ->
          [state]

        [%ImpactedByAlert{alert: alert, location: location, mode: mode} | _] = states ->
          {state_destinations, routes, direction_id} =
            get_combined_destinations_routes_direction_ids(states)

          direction_names =
            routes
            |> List.first()
            |> Route.normalized_direction_names()

          [
            %ImpactedByAlert{
              alert: alert,
              destinations: state_destinations,
              direction_id: direction_id,
              displayed_headsign:
                get_common_headsign(
                  state_destinations,
                  direction_names,
                  direction_id,
                  mode != :bus
                ),
              location: location,
              mode: mode,
              routes: routes
            }
          ]
      end
    end)
  end

  @spec combine_no_service_states_for_section([RDS.NoService.t()]) :: [RDS.NoService.t()]
  defp combine_no_service_states_for_section([%NoService{} | _] = states) do
    {state_destinations, routes, direction_id} =
      get_combined_destinations_routes_direction_ids(states)

    representative_route = List.first(routes)

    [
      %NoService{
        destinations: state_destinations,
        displayed_headsign:
          if is_nil(representative_route) do
            nil
          else
            get_common_headsign(
              state_destinations,
              Route.normalized_direction_names(representative_route),
              direction_id
            )
          end,
        routes: routes,
        direction_id: direction_id
      }
    ]
  end

  @spec combine_service_ended_states_for_section([RDS.ServiceEnded.t()]) :: [RDS.ServiceEnded.t()]
  defp combine_service_ended_states_for_section([%ServiceEnded{routes: [route]} | _] = states) do
    {state_destinations, routes, direction_id} =
      get_combined_destinations_routes_direction_ids(states)

    [
      %ServiceEnded{
        destinations: state_destinations,
        displayed_headsign:
          get_common_headsign(
            state_destinations,
            Route.normalized_direction_names(route),
            direction_id
          ),
        last_schedule: nil,
        routes: routes
      }
    ]
  end

  @spec combine_headway_states_for_section([RDS.Headways.t()]) :: [RDS.Headways.t()]
  defp combine_headway_states_for_section([%Headways{routes: [route], range: range} | _] = states) do
    {state_destinations, routes, direction_id} =
      get_combined_destinations_routes_direction_ids(states)

    [
      %Headways{
        displayed_headsign:
          get_common_headsign(
            state_destinations,
            Route.normalized_direction_names(route),
            direction_id
          ),
        destinations: state_destinations,
        range: range,
        routes: routes
      }
    ]
  end

  @spec get_combined_destinations_routes_direction_ids([RDS.item()]) ::
          {[RDS.destination()], [Route.t()], Trip.direction() | nil}
  defp get_combined_destinations_routes_direction_ids(states) do
    direction_id =
      states
      |> Enum.map(fn
        %NoService{direction_id: direction_id} -> direction_id
        %ServiceEnded{last_schedule: %Schedule{direction_id: direction_id}} -> direction_id
        %Headways{direction_id: direction_id} -> direction_id
        %ImpactedByAlert{direction_id: direction_id} -> direction_id
      end)
      |> Enum.uniq()
      |> case do
        [nil] -> nil
        [one_direction] -> one_direction
        _ -> nil
      end

    state_destinations = states |> Enum.flat_map(& &1.destinations) |> Enum.uniq()

    routes = states |> Enum.flat_map(& &1.routes) |> Enum.uniq()

    {state_destinations, routes, direction_id}
  end

  defp maybe_combine_headway_states(headway_states, lines_in_other_states)
       when length(headway_states) > 1 do
    headway_states
    |> Enum.reject(fn %Headways{
                        destinations: [
                          {_stop, %Line{id: line_id}, _headsign}
                        ],
                        direction_id: direction_id
                      } ->
      MapSet.member?(lines_in_other_states, {line_id, direction_id})
    end)
    |> Enum.group_by(fn %Headways{
                          destinations: [
                            {_stop, %Line{id: line_id}, _headsign}
                          ],
                          direction_id: direction_id
                        } ->
      {line_id, direction_id}
    end)
    |> Enum.flat_map(fn {{_line_id, direction_id}, states} ->
      %Headways{routes: [route], displayed_headsign: headsign, range: range} = hd(states)

      # If there are multiple headways with the same line but different headsigns,
      # combine them and use the direction name
      displayed_headsign =
        if length(states) == 1,
          do: headsign,
          else: route |> Route.normalized_direction_names() |> Enum.at(direction_id)

      [
        %Headways{
          destinations: states |> Enum.flat_map(& &1.destinations),
          routes: states |> Enum.flat_map(& &1.routes) |> Enum.uniq(),
          direction_id: direction_id,
          range: range,
          displayed_headsign: displayed_headsign
        }
      ]
    end)
  end

  defp maybe_combine_headway_states(headways, _line_direction_pairs), do: headways

  @spec get_common_headsign([destination()], [String.t()], Trip.direction(), boolean()) ::
          String.t()
  defp get_common_headsign(
         [{_stop, %Line{id: line_id}, headsign} | _] = destinations,
         direction_names,
         direction_id,
         use_directional_name \\ true
       ) do
    cond do
      # Use the headsign if all destinations have the same headsign,
      Enum.all?(destinations, fn {_stop, _line, other_headsign} ->
        headsign == other_headsign
      end) ->
        headsign

      # Use the direction name if destinations have the same direction name,
      use_directional_name &&
          (direction_id != nil and
             Enum.all?(
               destinations,
               fn {_stop, %Line{id: other_line_id}, _other_headsign} ->
                 line_id == other_line_id
               end
             )) ->
        Enum.at(direction_names, direction_id)

      true ->
        nil
    end
  end

  @spec scheduled_service_state(
          Schedule.t() | nil,
          Schedule.t() | nil,
          Headway.range() | nil,
          boolean(),
          DateTime.t()
        ) :: scheduled_service_state()
  defp scheduled_service_state(nil = _first, nil = _last, _headways, _last_departed?, _now),
    do: :none

  defp scheduled_service_state(_first, _last, _headways, true = _last_departed?, _now),
    do: :after

  defp scheduled_service_state(first_schedule, last_schedule, headways, _last_departed?, now) do
    effective_start = first_schedule |> Schedule.time() |> effective_service_time(headways)
    effective_end = last_schedule |> Schedule.time() |> effective_service_time(headways)

    cond do
      DateTime.compare(now, effective_start) == :lt -> :before
      DateTime.compare(now, effective_end) == :gt -> :after
      true -> :within
    end
  end

  defp effective_service_time(nil, _headways), do: nil
  defp effective_service_time(time, nil), do: time
  defp effective_service_time(time, {_low, high}), do: DateTime.add(time, -high, :minute)

  @spec last_trip_departed?(destination_key(), DateTime.t()) :: boolean()
  defp last_trip_departed?({stop_id, _line_id, headsign} = destination_key, now) do
    departure_times = @last_trip.last_trip_departure_times(destination_key)

    case {red_trunk_to_alewife?(stop_id, headsign), departure_times} do
      {true, [_last_departure_time_one, _last_departure_time_two] = departure_times} ->
        Enum.max(departure_times, DateTime)

      {false, [last_departure_time]} ->
        last_departure_time

      _ ->
        nil
    end
    |> after_last_trip_with_buffer?(now)
  end

  @spec group_by_destination([item]) :: %{destination_key() => [item]}
        when item: Departure.t() | Schedule.t()
  defp group_by_destination(items) do
    Enum.group_by(items, fn
      %Departure{} = d -> d |> departure_destination() |> to_destination_key()
      %Schedule{} = s -> s |> schedule_destination() |> to_destination_key()
    end)
  end

  @spec departure_destination(Departure.t()) :: destination()
  defp departure_destination(%Departure{} = departure) do
    {Departure.stop(departure), Departure.route(departure).line,
     Departure.representative_headsign(departure)}
  end

  defp schedule_destination(%Schedule{route: %Route{line: line}, trip: trip, stop: stop}) do
    {stop, line, Trip.representative_headsign(trip)}
  end

  @spec to_destination_key(destination()) :: destination_key()
  defp to_destination_key({%Stop{id: stop_id}, %Line{id: line_id}, headsign}),
    do: {stop_id, line_id, headsign}

  defp create_routes_for_section(
         departures,
         schedules,
         typical_patterns,
         %Params{mode: mode, route_ids: route_id_params} = _params
       ) do
    routes_for_section =
      (departures ++ schedules ++ typical_patterns)
      |> Enum.map(fn
        %Departure{} = departure -> Departure.route(departure)
        %RoutePattern{route: route} -> route
        %Schedule{route: route} -> route
      end)
      |> Enum.uniq()
      |> filter_for_route_id_params(route_id_params)
      |> filter_for_mode_param(mode)

    routes_for_section
  end

  @spec filter_for_route_id_params([Route.t()], [String.t()]) :: [Route.t()]
  defp filter_for_route_id_params(all_routes, []), do: all_routes

  defp filter_for_route_id_params(all_routes, route_id_params),
    do: Enum.filter(all_routes, fn route -> route.id in route_id_params end)

  @spec filter_for_mode_param([Route.t()], Mode.t()) :: [Route.t()]
  defp filter_for_mode_param(all_routes, mode),
    do: Enum.filter(all_routes, fn route -> route.type == Mode.to_route_type(mode) end)

  @spec fetch_relevant_alerts([Stop.id()], DateTime.t()) :: {:ok, [Alert.t()]} | :error
  defp fetch_relevant_alerts(stop_ids, now) do
    with {:ok, alerts} <- @alert.fetch(activities: [:board], stop_ids: stop_ids) do
      {:ok,
       Enum.filter(
         alerts,
         &(Alert.active?(&1, now) and Alert.is_service_eliminating_effect(&1.effect))
       )}
    end
  end

  @spec alerts_for_destinations([destination()], [Alert.t()], [RoutePattern.t()], Mode.t()) ::
          destination_alert_map()
  defp alerts_for_destinations(destinations, alerts, typical_patterns, mode) do
    Enum.reduce(destinations, %{}, fn {home_stop, _line, _headsign} = destination, acc ->
      case pattern_for_destination(destination, typical_patterns) do
        nil ->
          acc

        pattern ->
          alert_and_location =
            alerts
            |> Enum.map(
              &{&1, AlertLocation.location_from_route_pattern(&1, pattern, home_stop, mode)}
            )
            |> Enum.reject(fn
              {_alert, location} ->
                location == :elsewhere or location == :boundary_upstream or
                  location == :upstream
            end)
            |> Enum.sort_by(fn {alert, _location} -> alert.severity end)
            |> List.first()

          if is_nil(alert_and_location) do
            acc
          else
            Map.put(acc, destination, alert_and_location)
          end
      end
    end)
  end

  @spec pattern_for_destination(destination(), [RoutePattern.t()]) :: RoutePattern.t() | nil
  defp pattern_for_destination({stop, line, headsign}, typical_patterns) do
    Enum.find(typical_patterns, fn %RoutePattern{
                                     headsign: pattern_headsign,
                                     route: %Route{line: pattern_line},
                                     stops: pattern_stops
                                   } ->
      {base_headsign, _variation} = Headsign.headsign_with_variation(pattern_headsign)

      line == pattern_line and (headsign == base_headsign or headsign == pattern_headsign) and
        Enum.any?(pattern_stops, fn pattern_stop -> stop.id == pattern_stop.id end)
    end)
  end

  @spec section_state([RDS.item()]) :: :alert | :no_service | :service_ended | :headways | :normal
  defp section_state(states) do
    cond do
      Enum.all?(states, &is_struct(&1, ImpactedByAlert)) -> :alert
      Enum.all?(states, &is_struct(&1, NoService)) -> :no_service
      Enum.all?(states, &is_struct(&1, ServiceEnded)) -> :service_ended
      Enum.all?(states, &is_struct(&1, Headways)) -> :headways
      true -> :normal
    end
  end

  @spec supports_alert?(Alert.t(), AlertLocation.t(), Mode.t()) :: boolean()
  # To be removed once we start supporting all effects, locations and modes we want
  # Right now is just a filter as we build out support for all types of alerts
  defp supports_alert?(%Alert{effect: effect}, location, mode)
       when effect in [:suspension, :detour, :snow_route] and mode == :bus,
       do: location == :inside or location == :boundary_downstream

  defp supports_alert?(%Alert{effect: effect}, location, mode)
       when effect in [:suspension, :shuttle],
       do:
         Mode.to_route_type(mode) in [:subway, :light_rail] and
           (location == :inside or location == :boundary_downstream)

  defp supports_alert?(%Alert{effect: effect}, location, mode)
       when effect in [:station_closure, :stop_closure, :stop_move, :stop_moved],
       do: Mode.to_route_type(mode) in [:subway, :light_rail, :bus] and location == :inside

  defp supports_alert?(_alert, _location, _mode), do: false

  defp red_trunk_to_alewife?(stop_id, "Alewife") when stop_id in @red_trunk, do: true

  defp red_trunk_to_alewife?(_stop_id, _headsign), do: false

  defp after_last_trip_with_buffer?(nil, _now), do: false

  defp after_last_trip_with_buffer?(last_trip_departure_time, now) do
    departure_time_with_buffer =
      DateTime.add(
        last_trip_departure_time,
        @last_trip_buffer_seconds,
        :second
      )

    DateTime.after?(now, departure_time_with_buffer)
  end

  defp extract_line_direction_pairs(
         %{destinations: [{_stop, %Line{id: line_id}, _headsign}]} = state
       ) do
    case state do
      %NoService{direction_id: nil} ->
        []

      %ImpactedByAlert{direction_id: direction_id} ->
        [{line_id, direction_id}]

      %NoService{direction_id: direction_id} ->
        [{line_id, direction_id}]

      %Countdowns{departures: [departure | _]} ->
        [{line_id, Departure.direction_id(departure)}]

      %FirstTrip{first_schedule: %Schedule{trip: %Trip{direction_id: direction_id}}} ->
        [{line_id, direction_id}]

      %ServiceEnded{last_schedule: %Schedule{trip: %Trip{direction_id: direction_id}}} ->
        [{line_id, direction_id}]
    end
  end
end

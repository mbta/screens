defmodule Screens.V2.WidgetInstance.Departures do
  @moduledoc """
  Provides real-time departure information, consisting of an ordered list of "sections".
  """

  alias Screens.Alerts.Alert
  alias Screens.Alerts.AlertTextUtil
  alias Screens.Headsigns.Headsign
  alias Screens.Headways
  alias Screens.Predictions.Prediction
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.Util
  alias Screens.Util.Assets
  alias Screens.V2.Departure
  alias Screens.V2.WidgetInstance.Departures
  alias Screens.V2.WidgetInstance.Serializer.RoutePill
  alias Screens.V2.WidgetInstance.Utils
  alias ScreensConfig.Departures.{Header, Layout, Mode}
  alias ScreensConfig.Departures.Header.WayfindingInformation
  alias ScreensConfig.{FreeTextLine, Screen}
  alias ScreensConfig.Schedule, as: ScheduleConfig
  alias ScreensConfig.Screen.PreFare

  defmodule NormalSection do
    @moduledoc "Section which includes a number of independent 'rows' or items."
    defmodule SpecialTripRow do
      @moduledoc "Row that indicates if a trip is either a first trip of the day or the service has ended for a particular destination"

      @type t :: %__MODULE__{
              schedule: Schedule.t(),
              special_trip_type: :first_trip | :service_ended
            }
      defstruct [:schedule, :special_trip_type]
    end

    defmodule HeadwayRow do
      @moduledoc "Row that displays Headway information for a particular destination"

      @type t :: %__MODULE__{
              route: Route.t(),
              direction_id: Trip.direction() | nil,
              range: Headways.range(),
              displayed_headsign: String.t()
            }
      defstruct [:route, :direction_id, :range, :displayed_headsign]
    end

    defmodule AlertRow do
      @moduledoc "Row that displays Alert information about destination(s)"

      @type t :: %__MODULE__{
              alert: Alert.t(),
              direction_id: Trip.direction() | nil,
              displayed_headsign: String.t(),
              home_stop: Stop.t(),
              location: :here | :downstream,
              mode: Mode.t(),
              routes: [Route.t()]
            }
      defstruct [
        :alert,
        :direction_id,
        :displayed_headsign,
        :home_stop,
        :location,
        :mode,
        :routes
      ]
    end

    @type row ::
            Departure.t()
            | SpecialTripRow.t()
            | HeadwayRow.t()
            | AlertRow.t()
            | FreeTextLine.t()

    @type t :: %__MODULE__{
            header: Header.t(),
            layout: Layout.t(),
            grouping_type: :time | :destination,
            mode: Mode.t() | :header,
            rows: [row()]
          }
    defstruct header: nil, layout: nil, grouping_type: :time, mode: nil, rows: []
  end

  defmodule HeadwaySection do
    @moduledoc "Section consisting of a 'trains every X-Y minutes' message."
    alias Screens.Headways

    @type t :: %__MODULE__{
            headsign: String.t() | nil,
            route: Route.t(),
            time_range: Headways.range()
          }
    defstruct ~w[headsign route time_range]a
  end

  defmodule OvernightSection do
    @moduledoc "Section consisting of a 'service ended' message."
    @type t :: %__MODULE__{header: Header.t(), headsign: String.t() | nil, routes: [Route.t()]}
    defstruct ~w[header headsign routes]a
  end

  defmodule NoDataSection do
    @moduledoc "Section consisting of a 'no departures' message."
    @type t :: %__MODULE__{mode: Mode.t()}
    defstruct ~w[mode]a
  end

  defmodule NoServiceSection do
    @moduledoc "Section consisting of a 'no service' message."
    @type t :: %__MODULE__{
            headsign: String.t() | nil,
            routes: [Route.t()],
            header: Header.t()
          }
    defstruct ~w[headsign routes header]a
  end

  @type section ::
          HeadwaySection.t()
          | NormalSection.t()
          | OvernightSection.t()
          | NoDataSection.t()
          | NoServiceSection.t()

  @type t :: %__MODULE__{
          screen: Screen.t(),
          sections: [section()],
          slot_names: list(atom()),
          order: non_neg_integer(),
          now: DateTime.t()
        }
  defstruct screen: nil, sections: [], slot_names: [], order: 0, now: nil

  # Possible type representations for predictions and schedules
  # for the client to determine how to display the time until departure.
  @type serialized_text :: %{type: :text, text: String.t()}
  @type serialized_minutes :: %{type: :minutes, minutes: non_neg_integer()}
  @type serialized_timestamp :: %{
          type: :timestamp,
          hour: pos_integer(),
          minute: non_neg_integer()
        }
  @type serialized_status :: %{type: :status, pages: [String.t()]}
  @type serialized_overnight :: %{type: :overnight}

  @typedoc "All possible serialized time representations"
  @type serialized_time ::
          serialized_text()
          | serialized_minutes()
          | serialized_timestamp()
          | serialized_status()
          | serialized_overnight()

  @typep serialized_time_with_crowding :: %{
           required(:id) => String.t(),
           required(:time) => serialized_time(),
           required(:scheduled_time) => serialized_timestamp() | nil,
           required(:crowding) => pos_integer() | nil,
           required(:is_live) => boolean(),
           required(:time_in_epoch) => integer()
         }

  @type serialized_headsign_lcd :: %{
          headsigns: [String.t()],
          variation: String.t() | nil
        }

  @type serialized_headsign_mercury :: %{
          headsign: String.t(),
          headsigns: [String.t()],
          variation: String.t() | nil
        }

  @type custom_pill :: %{color: String.t(), text: String.t()}

  @type free_text_route_pill ::
          Route.icon() | :green_b | :green_c | :green_d | :green_e | pos_integer() | custom_pill()

  @type serialized_headsign :: serialized_headsign_lcd | serialized_headsign_mercury

  @type serialized_no_data_section :: %{
          type: :no_data_section,
          text: FreeTextLine.t()
        }

  @type serialized_no_service_section :: %{
          type: :no_service_section,
          text: FreeTextLine.t(),
          header: String.t(),
          with_headsign: boolean()
        }

  @type serialized_headway_section :: %{
          type: :headway_section,
          text: FreeTextLine.t(),
          layout: :full_screen | :row | :row_with_headsign
        }

  @type serialized_normal_section_row :: %{
          id: String.t(),
          type: :departure_row,
          route: RoutePill.t(),
          headsign: serialized_headsign(),
          times_with_crowding: [serialized_time_with_crowding()],
          direction_id: Trip.direction() | nil,
          is_first_trip: boolean()
        }

  @type serialized_overnight_service_section :: %{
          type: :overnight_section,
          text: FreeTextLine.t(),
          header: String.t(),
          with_headsign: boolean()
        }

  @type serialized_normal_section :: %{
          # credo:disable-for-next-line Credo.Check.Design.TagTODO
          # TODO(dept_grouping): remove the `optional()` qualifier when all departure grouping is complete
          optional(:mode) => Mode.t(),
          type: :normal_section,
          rows: [serialized_normal_section_row()],
          layout: Layout.t(),
          header: String.t(),
          grouping_type: :time | :destination
        }

  @type serialized_section ::
          serialized_no_data_section()
          | serialized_no_service_section()
          | serialized_headway_section()
          | serialized_overnight_service_section()
          | serialized_normal_section()

  # Limits how many rows per section will be sent to the client.
  @max_rows_per_section 15
  @sl_route_ids ~w[741 742 743 746 749 751]

  @eink_app_ids [:bus_eink_v2, :gl_eink_v2]
  @icons_by_route_id %{
    "Green-B" => :green_b,
    "Green-C" => :green_c,
    "Green-D" => :green_d,
    "Green-E" => :green_e
  }

  defimpl Screens.V2.WidgetInstance do
    def priority(%Departures{screen: %Screen{app_params: %PreFare{}}}), do: [1]
    def priority(_instance), do: [2]

    def serialize(%Departures{sections: sections, screen: screen, now: now}) do
      is_only_section = match?([_], sections)

      %{
        sections:
          Enum.map(sections, &Departures.serialize_section(&1, screen, now, is_only_section))
      }
    end

    def slot_names(%Departures{slot_names: slot_names}), do: slot_names

    def page_groups(%Departures{screen: %Screen{app_params: %PreFare{}}}), do: [:departures]
    def page_groups(_instance), do: []

    def widget_type(_instance), do: :departures

    def valid_candidate?(_instance), do: true

    def audio_serialize(%Departures{sections: sections, screen: screen, order: order, now: now}) do
      %{
        order: order,
        sections: Enum.map(sections, &Departures.audio_serialize_section(&1, screen, now))
      }
    end

    def audio_sort_key(%Departures{screen: %Screen{app_params: %PreFare{}}, order: order}),
      do: [2, order]

    def audio_sort_key(%Departures{order: order}), do: [1, order]

    def audio_valid_candidate?(_instance), do: true

    def audio_view(_instance), do: ScreensWeb.V2.Audio.DeparturesView
  end

  @doc """
  Serializes a section for the screen JSON response.

  Normal sections use mode-specific grouping and layout behavior.
  """
  @spec serialize_section(section(), Screen.t(), DateTime.t(), boolean()) :: serialized_section()
  def serialize_section(section, screen, now, is_only_section \\ false)

  def serialize_section(%NoDataSection{mode: mode}, _screen, _now, _is_only_section) do
    text = %FreeTextLine{
      icon: Route.icon_from_mode(mode),
      text: ["Updates unavailable"]
    }

    %{type: :no_data_section, text: FreeTextLine.to_json(text)}
  end

  def serialize_section(
        %NoServiceSection{
          header: %Header{} = header,
          headsign: headsign,
          routes: routes
        },
        _screen,
        now,
        _is_only_section
      ) do
    text = %FreeTextLine{
      icon: route_pill(routes),
      text: [
        if headsign != nil do
          %{format: :bold, text: headsign}
        else
          "No service today"
        end
      ]
    }

    %{
      type: :no_service_section,
      header: wayfinding_with_s3_image_path(header, now) |> Header.to_json(),
      text: FreeTextLine.to_json(text),
      with_headsign: headsign != nil
    }
  end

  def serialize_section(
        %HeadwaySection{
          route: %Route{id: route_id},
          time_range: time_range,
          headsign: headsign
        },
        %Screen{app_id: :dup_v2},
        _now,
        is_only_section
      ) do
    pill_color = Route.color(route_id)

    layout =
      cond do
        is_only_section -> :full_screen
        headsign == nil -> :row
        true -> :row_with_headsign
      end

    text = get_headway_text(headsign, time_range, pill_color, route_id, is_only_section)

    %{type: :headway_section, text: FreeTextLine.to_json(text), layout: layout}
  end

  def serialize_section(
        %OvernightSection{
          header: %Header{} = header,
          headsign: headsign,
          routes: routes
        },
        _screen,
        now,
        _is_only_section
      ) do
    text = %FreeTextLine{
      icon: route_pill(routes),
      text: [
        if headsign do
          %{format: :bold, text: headsign}
        else
          "Service ended"
        end
      ]
    }

    %{
      type: :overnight_section,
      header: wayfinding_with_s3_image_path(header, now) |> Header.to_json(),
      text: FreeTextLine.to_json(text),
      with_headsign: headsign != nil
    }
  end

  def serialize_section(
        %NormalSection{
          rows: rows,
          layout: layout,
          header: %Header{} = header,
          grouping_type: grouping_type,
          mode: :ferry
        },
        screen,
        now,
        _is_only_section
      ) do
    serialized_rows =
      rows
      |> Enum.take(@max_rows_per_section)
      |> group_consecutive_departures(screen)
      |> Enum.map(&serialize_departure_group(&1, screen, now))

    %{
      type: :normal_section,
      rows: serialized_rows,
      layout: Layout.to_json(%{layout | min: 1}),
      header: wayfinding_with_s3_image_path(header, now) |> Header.to_json(),
      grouping_type: grouping_type,
      mode: :ferry
    }
  end

  def serialize_section(
        %NormalSection{
          rows: rows,
          layout: layout,
          header: %Header{} = header,
          grouping_type: grouping_type,
          mode: :bus
        },
        screen,
        now,
        _is_only_section
      ) do
    serialized_rows =
      rows
      |> Enum.map(&serialize_departure_group([&1], screen, now))
      |> Enum.sort_by(&route_grouping_departure_row_sort_key/1)
      |> maybe_group_departure_rows_by_route(screen)
      |> Enum.take(@max_rows_per_section)
      |> Enum.map(fn
        [serialized] -> serialized
        group -> combine_bus_departure_group(group)
      end)

    %{
      type: :normal_section,
      rows: serialized_rows,
      layout: Layout.to_json(%{layout | min: 1}),
      header: wayfinding_with_s3_image_path(header, now) |> Header.to_json(),
      grouping_type: grouping_type,
      mode: :bus
    }
  end

  def serialize_section(
        %NormalSection{
          rows: rows,
          header: %Header{} = header,
          layout: %Layout{max: max},
          grouping_type: :destination
        },
        screen,
        now,
        _is_only_section
      ) do
    serialized_rows =
      rows
      |> group_by_unique_destination()
      |> Enum.take(@max_rows_per_section)
      |> Enum.map(&serialize_departure_group(&1, screen, now))

    %{
      type: :normal_section,
      rows: serialized_rows,
      layout:
        Layout.to_json(%Layout{
          max: max,
          base: length(serialized_rows),
          min: 2,
          include_later: false
        }),
      header:
        header
        |> wayfinding_with_s3_image_path(now)
        |> Header.to_json(),
      grouping_type: :destination
    }
  end

  def serialize_section(
        %NormalSection{
          rows: rows,
          layout: layout,
          header: %Header{} = header,
          grouping_type: grouping_type
        },
        screen,
        now,
        _is_only_section
      ) do
    serialized_rows =
      rows
      |> Enum.take(@max_rows_per_section)
      |> group_consecutive_departures(screen)
      |> Enum.map(&serialize_departure_group(&1, screen, now))

    %{
      type: :normal_section,
      rows: serialized_rows,
      layout: Layout.to_json(layout),
      header:
        header
        |> wayfinding_with_s3_image_path(now)
        |> Header.to_json(),
      grouping_type: grouping_type
    }
  end

  defp wayfinding_with_s3_image_path(
         %{wayfinding_information: %{schedule: schedule}} = header,
         now
       ) do
    image_path_updater =
      if Utils.in_schedule_windows?(schedule, now) do
        &Assets.s3_asset_url/1
      else
        fn _ -> nil end
      end

    update_in(
      header,
      [Access.key(:wayfinding_information), Access.key(:image_path)],
      image_path_updater
    )
  end

  defp wayfinding_with_s3_image_path(header, _now), do: header

  def audio_serialize_section(%NormalSection{header: header} = section, screen, now) do
    header_readout =
      case header do
        %{read_as: header} when is_binary(header) ->
          header

        %{title: title, subtitle: subtitle} when is_binary(title) and is_binary(subtitle) ->
          "#{title}. #{String.replace(subtitle, "*", "")}"

        %{title: header} when is_binary(header) ->
          header

        _ ->
          nil
      end

    serialized_departure_groups =
      section
      |> group_section_rows_for_audio(screen.app_id, now)
      |> Enum.map(&audio_serialize_row_group(&1, screen, now))

    %{
      type: :normal_section,
      header: header_readout,
      departure_groups: serialized_departure_groups,
      wayfinding_readout: wayfinding_readout(header, now)
    }
  end

  def audio_serialize_section(
        %OvernightSection{header: header, headsign: headsign, routes: routes},
        _screen,
        now
      ) do
    header_readout =
      case header do
        %{read_as: header} when is_binary(header) ->
          header

        %{title: title, subtitle: subtitle} when is_binary(title) and is_binary(subtitle) ->
          "#{title}. #{String.replace(subtitle, "*", "")}"

        %{title: header} when is_binary(header) ->
          header

        _ ->
          nil
      end

    %{
      type: :overnight_section,
      headsign: headsign,
      header: header_readout,
      routes: routes,
      wayfinding_readout: wayfinding_readout(header, now)
    }
  end

  def audio_serialize_section(
        %NoServiceSection{header: header, headsign: headsign, routes: routes},
        _screen,
        now
      ) do
    header_readout =
      case header do
        %{read_as: header} when is_binary(header) ->
          header

        %{title: title, subtitle: subtitle} when is_binary(title) and is_binary(subtitle) ->
          "#{title}. #{String.replace(subtitle, "*", "")}"

        %{title: header} when is_binary(header) ->
          header

        _ ->
          nil
      end

    %{
      type: :no_service_section,
      headsign: headsign,
      header: header_readout,
      routes: routes,
      wayfinding_readout: wayfinding_readout(header, now)
    }
  end

  @spec wayfinding_readout(Header.t(), DateTime.t()) :: String.t() | nil
  defp wayfinding_readout(
         %Header{
           wayfinding_information: %WayfindingInformation{
             read_as: read_as,
             schedule: [%ScheduleConfig{} | _] = schedule
           }
         },
         now
       )
       when is_binary(read_as) do
    if Utils.in_schedule_windows?(schedule, now), do: read_as, else: nil
  end

  defp wayfinding_readout(_header, _now), do: nil

  defp audio_serialize_row_group({:notice, free_text}, _, _now) do
    {:notice, FreeTextLine.to_plaintext(free_text)}
  end

  defp audio_serialize_row_group(
         {:alert, [%NormalSection.AlertRow{} = alert_row]},
         _screen,
         now
       ) do
    {header_text, additional_text} = AlertTextUtil.alert_row_text(alert_row, now)

    {:alert, FreeTextLine.to_plaintext(header_text), FreeTextLine.to_plaintext(additional_text)}
  end

  defp audio_serialize_row_group({:normal, rows}, screen, now) do
    {
      :normal,
      serialize_departure_group(
        rows,
        screen,
        now,
        &RoutePill.serialize_for_audio_departure/4
      )
    }
  end

  @doc """
  Groups unique destinations together by their headsign and direction id
  """
  @spec group_by_unique_destination([NormalSection.row()]) :: [[NormalSection.row()]]
  def group_by_unique_destination(rows) do
    rows
    |> Enum.uniq_by(&row_destination(&1))
    |> Enum.map(&[&1])
  end

  # Sorts departure rows so alerts, timed departures, special times, and fallbacks render
  # in the expected route-grouping order.
  @spec route_grouping_departure_row_sort_key(map() | nil) :: {0..4, integer()}
  defp route_grouping_departure_row_sort_key(%{type: :alert_row}), do: {0, 0}

  defp route_grouping_departure_row_sort_key(%{times_with_crowding: [time | _]}),
    do: route_grouping_departure_row_sort_key(time)

  defp route_grouping_departure_row_sort_key(%{time_in_epoch: epoch}), do: {1, epoch}
  defp route_grouping_departure_row_sort_key(%{time: %{type: :overnight}}), do: {2, 0}
  defp route_grouping_departure_row_sort_key(%{time: %{type: :headway}}), do: {3, 0}
  defp route_grouping_departure_row_sort_key(_), do: {4, 0}

  # Groups serialized rows by route and headsign while preserving their first-seen order.
  @spec group_departure_rows_by_route([serialized_normal_section_row()]) ::
          [[serialized_normal_section_row()]]
  defp group_departure_rows_by_route(rows) do
    {keys, groups} =
      Enum.reduce(rows, {[], %{}}, fn serialized, {keys, groups} ->
        key = route_grouping_key(serialized)

        case Map.fetch(groups, key) do
          {:ok, group} ->
            {keys, Map.put(groups, key, [serialized | group])}

          :error ->
            {[key | keys], Map.put(groups, key, [serialized])}
        end
      end)

    keys
    |> Enum.reverse()
    |> Enum.map(fn key -> groups |> Map.fetch!(key) |> Enum.reverse() end)
  end

  @spec maybe_group_departure_rows_by_route([serialized_normal_section_row()], Screen.t()) ::
          [[serialized_normal_section_row()]]
  defp maybe_group_departure_rows_by_route(rows, %Screen{app_id: :dup_v2}),
    do: Enum.chunk_by(rows, fn _ -> make_ref() end)

  defp maybe_group_departure_rows_by_route(rows, _screen), do: group_departure_rows_by_route(rows)

  # First trips remain separate, while regular timed trips group by route and headsign.
  @spec route_grouping_key(map()) ::
          {RoutePill.t(), serialized_headsign()} | reference()
  defp route_grouping_key(%{is_first_trip: true}), do: make_ref()

  defp route_grouping_key(%{
         route: route,
         headsign: headsign,
         times_with_crowding: [%{time_in_epoch: _} | _]
       }),
       do: {route, headsign}

  defp route_grouping_key(_serialized), do: make_ref()

  # Combines a route/headsign group into one row and derives its ID from all grouped departures.
  @spec combine_bus_departure_group([serialized_normal_section_row()]) ::
          serialized_normal_section_row()
  defp combine_bus_departure_group(group) do
    [first_serialized | _] = group

    id =
      group
      |> Enum.flat_map(& &1.times_with_crowding)
      |> Enum.map(& &1.id)
      |> Enum.sort()
      |> Enum.join("")
      |> hash_and_encode()

    times_with_crowding = Enum.flat_map(group, & &1.times_with_crowding)

    Map.merge(first_serialized, %{id: id, times_with_crowding: times_with_crowding})
  end

  @doc """
  Groups consecutive departures that have the same route and headsign.
  Rows that are not departures are never grouped.
  """
  @spec group_consecutive_departures([NormalSection.row()], Screen.t()) :: [
          [NormalSection.row()]
        ]
  def group_consecutive_departures(rows, screen)

  def group_consecutive_departures(rows, %Screen{app_id: :dup_v2}) do
    Enum.chunk_by(rows, fn _ -> make_ref() end)
  end

  def group_consecutive_departures(rows, _screen) do
    Enum.chunk_by(rows, &row_departure_grouping(&1))
  end

  # Groups all departures of the same route and headsign.
  #
  # The list is ordered by the occurrence of the _first_ departure of each group - later
  # departures can "leapfrog" ahead of other ones of a different route/headsign if there's an
  # earlier departure of the same route/headsign.
  @spec group_section_rows_for_audio(NormalSection.t(), Screen.app_id(), now :: DateTime.t()) ::
          list(
            {:normal, [Departure.t()]}
            | {:notice, FreeTextLine.t()}
            | {:normal, [NormalSection.SpecialTripRow.t()]}
            | {:normal, [NormalSection.HeadwayRow.t()]}
            | {:alert, [NormalSection.AlertRow.t()]}
          )
  defp group_section_rows_for_audio(
         %NormalSection{rows: rows, grouping_type: grouping_type} = section,
         app_id,
         now
       ) do
    rows
    |> take_max_rows_for_audio(section)
    |> Util.group_by_with_order(&row_departure_grouping(&1))
    |> Enum.map(fn
      {ref, [%FreeTextLine{} = text]} when is_reference(ref) ->
        {:notice, text}

      {_key, [%Departure{} | _] = departures} ->
        {:normal, filter_audio_departure_group(departures, grouping_type, app_id, now)}

      {_key, [%NormalSection.HeadwayRow{}] = headway} ->
        {:normal, headway}

      {_key, [%NormalSection.SpecialTripRow{}] = special_trip} ->
        {:normal, special_trip}

      {_key, [%NormalSection.AlertRow{}] = alert} ->
        {:alert, alert}
    end)
  end

  # Don't limit total rows when using destination-based grouping.
  defp take_max_rows_for_audio(rows, %NormalSection{grouping_type: :destination}), do: rows

  # Try to limit the readout to a reasonable number of departures based on the configured layout.
  # Assume "Later Departures" fits a certain fixed number of additional departures; this will not
  # align precisely with the visual presentation.
  defp take_max_rows_for_audio(rows, %NormalSection{
         layout: %Layout{base: base, max: max, include_later: include_later}
       }) do
    Enum.take(rows, (max || base || @max_rows_per_section) + if(include_later, do: 4, else: 0))
  end

  @spec row_departure_grouping(NormalSection.row()) :: {Route.t(), String.t()} | reference()
  defp row_departure_grouping(%Departure{} = row), do: row_destination(row)

  # Only departures can share a serializer group. Headways and special trips have
  # their own row serializers, even when their route and headsign match a departure.
  defp row_departure_grouping(_row), do: make_ref()

  @spec row_destination(NormalSection.row()) :: {Route.t(), String.t()} | reference()
  defp row_destination(%Departure{} = row),
    do: {Departure.route(row), Departure.headsign(row)}

  defp row_destination(%NormalSection.SpecialTripRow{
         schedule: %Schedule{route: route} = schedule
       }),
       do: {route, Schedule.headsign(schedule)}

  defp row_destination(%NormalSection.HeadwayRow{}), do: make_ref()

  defp row_destination(%NormalSection.AlertRow{}), do: make_ref()

  defp row_destination(%FreeTextLine{}), do: make_ref()

  # When using destination-based grouping, only read out the "next" departure, in line with the
  # visual presentation.
  defp filter_audio_departure_group([first_departure | _], :destination, _app_id, _now) do
    [first_departure]
  end

  # On Sectionals using time-based grouping, only read out the "following" departure when the
  # "next" one is very soon.
  defp filter_audio_departure_group([first_departure | _] = group, :time, :busway_v2, now) do
    if first_departure |> Departure.time() |> DateTime.diff(now, :minute) <= 2 do
      Enum.take(group, 2)
    else
      [first_departure]
    end
  end

  # By default, when using time-based grouping, always read out both the "next" and "following"
  # departure if available.
  defp filter_audio_departure_group(departures, :time, _app_id, _now) do
    Enum.take(departures, 2)
  end

  defp serialize_departure_group(
         rows,
         screen,
         now,
         route_pill_serializer \\ &RoutePill.serialize_for_departure/4
       )

  defp serialize_departure_group(
         [
           %NormalSection.SpecialTripRow{
             schedule: %Schedule{id: id} = schedule,
             special_trip_type: special_trip_type
           }
         ],
         %Screen{app_id: app_id} = screen,
         now,
         route_pill_serializer
       ) do
    departures = [%Departure{schedule: schedule}]

    %{
      id: hash_and_encode(id),
      type: :departure_row,
      route: serialize_route(departures, route_pill_serializer, screen),
      headsign: serialize_headsign(departures, screen),
      times_with_crowding:
        case special_trip_type do
          # First Trip Types are currently just departures, this will be modified later
          :first_trip ->
            Enum.map(departures, &serialize_time_with_crowding(&1, screen, now))

          :service_ended ->
            [%{id: id, time: %{type: :overnight, with_text: app_id != :dup_v2, is_live: false}}]
        end,
      direction_id: serialize_direction_id(departures),
      is_first_trip: special_trip_type == :first_trip
    }
  end

  defp serialize_departure_group(
         [
           %NormalSection.HeadwayRow{
             route: route,
             direction_id: direction_id,
             range: {lo, hi},
             displayed_headsign: headsign
           }
         ],
         %Screen{app_id: :dup_v2} = screen,
         _now,
         route_pill_serializer
       ) do
    id = hash_and_encode(route.id <> (headsign || ""))

    %{
      id: id,
      type: :departure_row,
      route: route_pill_serializer.(route, nil, screen, true),
      headsign: %{headsigns: [headsign]},
      times_with_crowding: [%{id: id, time: %{type: :status, pages: ["every #{lo}-#{hi}m"]}}],
      direction_id: direction_id
    }
  end

  defp serialize_departure_group(
         [
           %NormalSection.HeadwayRow{
             route: route,
             direction_id: direction_id,
             range: {lo, hi},
             displayed_headsign: headsign
           }
         ],
         screen,
         _now,
         route_pill_serializer
       ) do
    id = hash_and_encode(route.id <> (headsign || ""))

    headsign =
      if headsign == nil do
        %{headsigns: [], variation: nil}
      else
        {base_headsign, variation} = Headsign.headsign_with_variation(headsign)
        %{headsigns: Headsign.abbreviations(base_headsign), variation: variation}
      end

    %{
      id: id,
      type: :departure_row,
      route: route_pill_serializer.(route, nil, screen, true),
      headsign: headsign,
      times_with_crowding: [%{id: id, time: %{type: :headway, range: %{lo: lo, hi: hi}}}],
      direction_id: direction_id
    }
  end

  defp serialize_departure_group(
         [
           %NormalSection.AlertRow{
             alert: %Alert{id: alert_id, effect: effect},
             mode: mode,
             routes: routes
           } = alert_row
         ],
         screen,
         now,
         route_pill_serializer
       ) do
    {header_text, additional_text} = AlertTextUtil.alert_row_text(alert_row, now)

    {route_icon, color} =
      case {mode, routes} do
        # combined mode sections, show subway black icon
        {nil, _routes} ->
          {%{type: :icon, icon: :subway, color: :black}, nil}

        # one route, show that route pill along with the color associated with it
        {_mode, [single_route]} ->
          {route_pill_serializer.(single_route, nil, screen, true), Route.color(single_route.id)}

        # if we're a CR, Bus or Ferry mode, we can just combine them into one combined mode pill
        {mode, _routes} when mode in [:cr, :bus, :ferry] ->
          route_type = Mode.to_route_type(mode)
          {RoutePill.serialize_route_type_for_alert(route_type), Route.color_from_mode(mode)}

        # othewise show the regular route (GL pills already are consolidated with this logic)
        {_mode, [representative_route | _]} ->
          {route_pill_serializer.(representative_route, nil, screen, true),
           Route.color(representative_route.id)}
      end

    %{
      id: hash_and_encode(alert_id),
      type: :alert_row,
      route: route_icon,
      header_text: FreeTextLine.to_json(header_text),
      additional_text: FreeTextLine.to_json(additional_text),
      icon: %{effect: effect, color: color}
    }
  end

  defp serialize_departure_group([%FreeTextLine{} = text], _screen, _now, _pill_serializer) do
    %{
      type: :notice_row,
      text: FreeTextLine.to_json(text)
    }
  end

  defp serialize_departure_group(
         rows,
         screen,
         now,
         route_pill_serializer
       ) do
    row_id =
      rows
      |> Enum.map(&Departure.id(&1))
      |> Enum.sort()
      |> Enum.join("")
      |> hash_and_encode()

    %{
      id: row_id,
      type: :departure_row,
      route: serialize_route(rows, route_pill_serializer, screen),
      headsign: serialize_headsign(rows, screen),
      times_with_crowding: Enum.map(rows, &serialize_time_with_crowding(&1, screen, now)),
      direction_id: serialize_direction_id(rows)
    }
  end

  @spec serialize_route(
          [Departure.t()],
          (Departure.t(), pos_integer() | nil, Screen.t(), boolean() -> RoutePill.t()),
          Screen.t()
        ) :: RoutePill.t()
  def serialize_route([first_departure | _], route_pill_serializer, screen) do
    route = Departure.route(first_departure)
    track_number = Departure.track_number(first_departure)

    route_pill_serializer.(route, track_number, screen, false)
  end

  @spec serialize_headsign([Departure.t()], Screen.t()) :: serialized_headsign()
  def serialize_headsign([first_departure | _], %Screen{app_id: :dup_v2} = screen) do
    headsign =
      first_departure
      |> Departure.headsign()
      |> simplify_shuttle_headsign(first_departure, screen)

    %{headsigns: Headsign.abbreviations(headsign), variation: nil}
  end

  def serialize_headsign([first_departure | _], %Screen{app_id: app_id})
      when app_id in @eink_app_ids do
    {base_headsign, variation} =
      first_departure
      |> Departure.headsign()
      |> Headsign.headsign_with_variation()

    %{headsign: base_headsign, headsigns: [base_headsign], variation: variation}
  end

  def serialize_headsign([first_departure | _], screen) do
    {base_headsign, variation} =
      first_departure
      |> Departure.headsign()
      |> simplify_shuttle_headsign(first_departure, screen)
      |> Headsign.headsign_with_variation()

    %{headsigns: Headsign.abbreviations(base_headsign), variation: variation}
  end

  @doc """
  Removes "Shuttle" from parenthetical suffixes for routes showing a special shuttle pill.
  If the parentheses contain only "Shuttle", removes the entire parenthetical.
  If the parentheses contain a descriptor like "Express Shuttle" or "Local Shuttle",
  keeps the descriptor but removes "Shuttle".
  """
  @spec simplify_shuttle_headsign(String.t(), Departure.t(), Screen.t()) :: String.t()
  def simplify_shuttle_headsign(headsign, departure, screen) do
    if RoutePill.shuttle_route?(Departure.route(departure), screen) do
      case Regex.run(~r/^(.*?)\s*\(([^)]*?)\s*shuttle\s*\)\s*$/i, headsign) do
        [_, base, prefix] ->
          trimmed_prefix = String.trim(prefix)

          if trimmed_prefix == "" do
            String.trim(base)
          else
            String.trim(base) <> " (" <> trimmed_prefix <> ")"
          end

        nil ->
          headsign
      end
    else
      headsign
    end
  end

  @spec serialize_time_with_crowding(Departure.t(), Screen.t(), DateTime.t()) ::
          serialized_time_with_crowding()
  def serialize_time_with_crowding(departure, screen, now) do
    departure
    |> serialize_time(screen, now)
    |> Map.merge(%{id: Departure.id(departure), crowding: serialize_crowding(departure, screen)})
  end

  def serialize_direction_id([first_departure | _]) do
    Departure.direction_id(first_departure)
  end

  # DUPs don't display crowding information (space constraints, no design implemented for it).
  defp serialize_crowding(_departure, %Screen{app_id: :dup_v2}), do: nil
  # Otherwise, include crowding information for any valid departure.
  # Will return nil for schedules or predictions without crowding data.
  defp serialize_crowding(departure, _screen), do: Departure.crowding_level(departure)

  @spec serialize_time(Departure.t(), Screen.t(), DateTime.t()) ::
          %{
            :time => serialized_time() | nil,
            :time_in_epoch => integer(),
            optional(:scheduled_time) => serialized_timestamp() | nil,
            :is_live => boolean()
          }
  defp serialize_time(departure, %Screen{app_id: app_id}, now) when app_id in @eink_app_ids do
    departure_time = Departure.time(departure)
    second_diff = DateTime.diff(departure_time, now)
    minute_diff = round(second_diff / 60)

    time =
      cond do
        second_diff < 60 -> %{type: :text, text: "Now"}
        minute_diff < 60 -> %{type: :minutes, minutes: minute_diff}
        true -> serialize_timestamp(departure_time)
      end

    # See `docs/mercury_api.md`
    # Live Data icon not implemented yet for e-inks, just pass false for now
    %{time: time, time_in_epoch: DateTime.to_unix(departure_time), is_live: false}
  end

  defp serialize_time(%Departure{prediction: prediction} = departure, screen, now) do
    scheduled_time = Departure.scheduled_time(departure)
    %Route{type: route_type} = Departure.route(departure)
    always_timestamp? = route_type in [:ferry, :rail]
    predicted? = not is_nil(prediction)

    serialized_predicted_time =
      cond do
        Departure.cancelled?(departure) -> nil
        predicted? and not always_timestamp? -> serialize_realtime(departure, screen, now)
        true -> departure |> Departure.time() |> serialize_timestamp()
      end

    show_scheduled_departures? = route_type != :bus or serialized_predicted_time == nil

    serialized_scheduled_time =
      with true <- not is_nil(scheduled_time),
           time when is_nil(time) or time.type == :timestamp <- serialized_predicted_time,
           true <- show_scheduled_departures?,
           serialized = serialize_timestamp(scheduled_time),
           true <- serialized != serialized_predicted_time do
        serialized
      else
        _ -> nil
      end

    %{
      time: serialized_predicted_time,
      time_in_epoch: departure |> Departure.time() |> DateTime.to_unix(),
      scheduled_time: serialized_scheduled_time,
      is_live: predicted?
    }
  end

  @spec serialize_realtime(Departure.t(), Screen.t(), DateTime.t()) :: serialized_time()
  defp serialize_realtime(departure, screen, now) do
    %Route{type: route_type} = Departure.route(departure)
    subway? = route_type in [:light_rail, :subway]
    departure_time = Departure.time(departure)
    second_diff = DateTime.diff(departure_time, now)
    minute_diff = round(second_diff / 60)
    status_pages = parse_status_pages(departure, screen)

    cond do
      status_pages != nil -> %{type: :status, pages: status_pages}
      subway? and boarding?(departure, second_diff) -> %{type: :text, text: "BRD"}
      second_diff <= 30 -> %{type: :text, text: if(subway?, do: "ARR", else: "Now")}
      true -> %{type: :minutes, minutes: minute_diff}
    end
  end

  @spec serialize_timestamp(DateTime.t()) :: serialized_timestamp()
  defp serialize_timestamp(datetime) do
    local_time = Util.to_eastern(datetime)
    hour = 1 + Integer.mod(local_time.hour - 1, 12)
    minute = local_time.minute

    %{type: :timestamp, hour: hour, minute: minute}
  end

  defp boarding?(
         %Departure{prediction: %Prediction{stop: %Stop{id: stop_id}} = prediction} = departure,
         seconds
       ) do
    at_first_stop? = Departure.stop_type(departure) == :first_stop

    stopped_at_predicted_stop? =
      Departure.vehicle_status(departure) == :stopped_at and
        stop_id == Prediction.stop_for_vehicle(prediction)

    (seconds <= 90 and stopped_at_predicted_stop?) or (seconds <= 30 and at_first_stop?)
  end

  defp get_headway_text(
         headsign,
         {lo, hi},
         pill_color,
         route,
         true = _is_only_section
       ) do
    time_range =
      if headsign == "Ashmont/Braintree" do
        [%{format: :bold, text: "#{lo}-#{hi}m"}]
      else
        [%{format: :bold, text: "#{lo}-#{hi}"}, "minutes"]
      end

    {formatted_route, vehicle} =
      cond do
        String.starts_with?(route, "Green") -> {"Green", "trains"}
        route in @sl_route_ids -> {"Silver", "buses"}
        true -> {route, "trains"}
      end

    %FreeTextLine{
      icon: "subway-negative-black",
      text:
        [
          %{
            color: pill_color,
            text: "#{String.upcase(formatted_route)} LINE"
          },
          %{special: :break},
          "#{headsign} #{vehicle} every"
        ] ++ time_range
    }
  end

  defp get_headway_text(
         nil,
         {lo, hi},
         pill_color,
         _formatted_route,
         false = _is_only_section
       ) do
    %FreeTextLine{
      icon: pill_color,
      text: ["every", %{format: :bold, text: "#{lo}-#{hi}"}, "minutes"]
    }
  end

  defp get_headway_text(
         headsign,
         {lo, hi},
         pill_color,
         _formatted_route,
         false = _is_only_section
       ) do
    %FreeTextLine{
      icon: pill_color,
      text: [%{format: :bold, text: headsign}, %{format: :small, text: "every #{lo}-#{hi}m"}]
    }
  end

  @spec route_pill([Route.t()]) :: free_text_route_pill()
  defp route_pill([%Route{type: :bus, id: id}]) do
    %{color: :yellow, text: id}
  end

  defp route_pill([%Route{id: id} = single_route]) do
    case id do
      "Green-" <> _ ->
        Map.get(@icons_by_route_id, id)

      id ->
        case Integer.parse(id) do
          {number, ""} -> number
          _ -> Route.icon(single_route)
        end
    end
  end

  defp route_pill([route | _]), do: Route.icon(route)

  @spec parse_status_pages(Departure.t(), Screen.t()) :: [String.t()] | nil
  defp parse_status_pages(
         %Departure{prediction: %Prediction{status: status}},
         %Screen{app_id: :dup_v2}
       )
       when not is_nil(status) do
    # Status is only used on DUPs at this time. Matches "Stopped X stop(s) away" pattern
    # and returns pages like ["Stopped", "3 stops away"] or ["Stopped", "1 stop away"]
    Regex.run(~r/(Stopped) (\d+ stops? away)/, status, capture: :all_but_first)
  end

  defp parse_status_pages(_departure, _screen), do: nil

  defp hash_and_encode(departure_to_encode),
    do: :crypto.hash(:md5, departure_to_encode) |> Base.encode64()

  @doc """
  Exposes the maximum number of rows per section
  """
  @spec max_rows_per_section() :: non_neg_integer()
  def max_rows_per_section, do: @max_rows_per_section
end

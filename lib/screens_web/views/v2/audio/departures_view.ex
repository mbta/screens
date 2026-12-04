defmodule ScreensWeb.V2.Audio.DeparturesView do
  use ScreensWeb, :view

  def render("_widget.ssml", %{sections: sections, order: order}) do
    ~E|
      <%= render_intro(sections, order) %>
      <%= Enum.map(sections, &render_section/1) %>
    |
  end

  defp render_intro(sections, 0 = _order) do
    if Enum.all?(sections, &match?(%{type: :normal_section, departure_groups: []}, &1)) do
      ~E|<p>There are no upcoming trips at this time</p>|
    else
      ~E|<p>Upcoming trips:</p>|
    end
  end

  defp render_intro(_sections, _order), do: ~E||

  defp render_section(%{
         type: :normal_section,
         header: header,
         wayfinding_readout: wayfinding_readout,
         departure_groups: departure_groups
       })
       when is_binary(header) do
    ~E|<p><%= header %></p><%= wayfinding(wayfinding_readout) %><%= Enum.map(departure_groups, &render_departure_group/1) %>|
  end

  defp render_section(%{type: :normal_section, departure_groups: departure_groups}) do
    ~E|<%= Enum.map(departure_groups, &render_departure_group/1) %>|
  end

  defp render_section(%{
         type: type,
         header: header,
         wayfinding_readout: wayfinding_readout,
         headsign: headsign,
         routes: routes
       })
       when is_binary(header) and type in [:overnight_section, :no_service_section] do
    ~E|<p><%= header %></p><%= wayfinding(wayfinding_readout) %><%= section_text(type, headsign, routes) %>|
  end

  defp render_section(%{type: type, headsign: headsign, routes: routes})
       when type in [:overnight_section, :no_service_section] do
    ~E|<%= section_text(type, headsign, routes) %>|
  end

  defp wayfinding(readout) when is_binary(readout), do: ~E|<p><%= readout %></p>|
  defp wayfinding(_), do: ""

  defp render_departure_group({:notice, text}) do
    ~E|<p><s><%= text %></s></p>|
  end

  defp render_departure_group({:alert, header_text, additional_text}) do
    ~E|<p><s><%= header_text %></s> <s><%=additional_text %></s></p>|
  end

  defp render_departure_group({:normal, departures_group}) do
    %{
      route: route,
      headsign: headsign,
      times_with_crowding: times_with_crowding
    } = departures_group

    ~E|<p><%= render_times_with_crowding(times_with_crowding, route, headsign) %></p>|
  end

  defp render_times_with_crowding(times_with_crowding, route, headsign) do
    times_with_crowding
    |> Enum.with_index()
    |> Enum.map(&render_time_with_crowding(&1, route, headsign))
  end

  defp render_time_with_crowding(
         {%{time: %{range: %{lo: lo, hi: hi}}}, 0},
         %{vehicle_type: vehicle_type},
         %{headsigns: [full_name | _]}
       ) do
    plural_vehicle_type = to_string(vehicle_type || :trip) <> "s"

    content =
      build_text([
        full_name <> ",",
        {plural_vehicle_type, fn v -> ~E|<%= v %>| end},
        "every",
        lo,
        "to",
        hi,
        "minutes"
      ])

    ~E|<s><%= content %></s>|
  end

  # Cancelled departures are serialized with a nil time
  defp render_time_with_crowding(
         {%{time: nil, scheduled_time: scheduled_time}, index},
         route,
         headsign
       ) do
    prefix = if index == 0, do: "The,", else: "The following,"
    route_headsign_rendered = render_route_headsign(route, headsign)

    content =
      build_text([
        prefix,
        route_headsign_rendered,
        {scheduled_time, fn t -> ~E|scheduled for, <%= render_time(t) %>,| end},
        "is cancelled"
      ])

    ~E|<s><%= content %></s>|
  end

  defp render_time_with_crowding({%{crowding: crowding, time: time}, 0}, route, headsign) do
    route_headsign_rendered = render_route_headsign(route, headsign)
    crowding_rendered = render_crowding_level(crowding)
    preposition = preposition_for_time_type(time.type)

    content =
      build_text([
        "The next,",
        route_headsign_rendered,
        if(time_is_arr_brd?(time), do: nil, else: "arrives"),
        preposition,
        {time, &render_time/1},
        {crowding_rendered, fn c -> ~E|<break strength="medium"/> and <%= c %>| end}
      ])

    ~E|<s><%= content %></s>|
  end

  defp render_time_with_crowding({%{crowding: crowding, time: time}, _}, route, headsign) do
    route_headsign_rendered =
      if String.starts_with?(route.id, "Green") do
        render_route_headsign(route, headsign)
      else
        render_route_headsign(route, nil)
      end

    crowding_rendered = render_crowding_level(crowding)
    preposition = preposition_for_time_type(time.type)

    prefix =
      case time.type do
        :timestamp -> "A later,"
        _ -> "The following,"
      end

    content =
      build_text([
        prefix,
        route_headsign_rendered,
        if(time_is_arr_brd?(time), do: nil, else: "arrives"),
        preposition,
        {time, &render_time/1},
        {crowding_rendered, fn c -> ~E|<break strength="medium"/> and <%= c %>| end}
      ])

    ~E|<s><%= content %></s>|
  end

  defp render_time_with_crowding({%{time: %{type: :overnight}}, _}, _route, %{
         headsigns: [full_name | _]
       }) do
    build_text([full_name, ", service has ended."])
  end

  defp render_route_headsign(
         %{route_text: route_text, vehicle_type: vehicle_type, track_number: track_number},
         headsign
       ) do
    build_text([
      {route_text, &render_route/1},
      {vehicle_type || "trip", fn v -> ~E|<%= v %>| end},
      {headsign, fn h -> ~E|to, <%= render_headsign(h) %>;| end},
      {track_number, fn tn -> render_track_number(tn, vehicle_type) end}
    ])
  end

  defp render_track_number(nil, _), do: ~E""

  defp render_track_number(track_number, :bus) do
    track_number =
      String.replace(
        track_number,
        ~r/\D+/,
        ~S(<say-as interpret-as="spell-out">\0</say-as>)
      )

    ~E|at berth, <%= raw(track_number) %>,|
  end

  defp render_track_number(track_number, _), do: ~E|on track, <%= track_number %>,|

  defp render_route(route_text) do
    cond do
      String.contains?(route_text, "/") and match?([_, _], String.split(route_text, "/")) ->
        [part1, part2] = String.split(route_text, "/")

        ~E|<say-as interpret-as="address"><%= part1 %></say-as>,<say-as interpret-as="address"><%= part2 %></say-as>,|

      match?({_bus_route, ""}, Integer.parse(route_text)) ->
        ~E|<say-as interpret-as="address"><%= route_text %></say-as>,|

      true ->
        ~E|<%= route_text %>,|
    end
  end

  defp render_headsign(%{headsigns: [headsign | _], variation: nil}) do
    ~E|<%= headsign %>|
  end

  defp render_headsign(%{headsigns: [headsign | _], variation: variation}) do
    ~E|<%= headsign %> <%= variation %>|
  end

  defp render_time(%{type: :text, text: "BRD"}), do: "is now boarding"
  defp render_time(%{type: :text, text: "ARR"}), do: "is now arriving"
  defp render_time(%{type: :text, text: "Now"}), do: "is now arriving"

  defp render_time(%{type: :minutes, minutes: minute_diff}) when minute_diff <= 60 do
    ~E|<%= minute_diff %>, <%= pluralize_minutes(minute_diff) %>|
  end

  defp render_time(%{type: :minutes, minutes: minute_diff}) when minute_diff > 60 do
    hour = div(minute_diff, 60)
    minute_remainder = rem(minute_diff, 60)

    ~E|<%= hour %>, <%= pluralize_hours(hour) %>, and, <%= minute_remainder %>, <%= pluralize_minutes(minute_remainder) %>|
  end

  defp render_time(%{type: :timestamp, hour: hour, minute: minute}) do
    minute_string = if minute < 10, do: "0#{minute}", else: "#{minute}"
    ~E|<%= hour %>:<%= minute_string %>|
  end

  defp pluralize_minutes(1), do: "minute"
  defp pluralize_minutes(_), do: "minutes"

  defp pluralize_hours(1), do: "hour"
  defp pluralize_hours(_), do: "hours"

  defp preposition_for_time_type(:text), do: nil
  defp preposition_for_time_type(:minutes), do: "in,"
  defp preposition_for_time_type(:timestamp), do: "at,"

  defp render_crowding_level(1), do: "is currently not crowded"
  defp render_crowding_level(2), do: "currently has some crowding"
  defp render_crowding_level(3), do: "is currently crowded"
  defp render_crowding_level(nil), do: nil

  defp time_is_arr_brd?(time) do
    match?(%{type: :text}, time)
  end

  defp identity_render(value), do: ~E|<%= value %>|

  defp build_text(value_renderers) do
    value_renderers
    |> Enum.reject(fn
      {value, renderer} when is_function(renderer) -> is_nil(value)
      value -> is_nil(value)
    end)
    |> Enum.map(fn
      {value, renderer} when is_function(renderer) -> renderer.(value)
      value -> identity_render(value)
    end)
    |> Enum.intersperse(~E| |)
  end

  # `section_text/2` will eventually be changed to use modes in Params
  # but will require a slight overhaul in our Departures Sections
  defp section_text(section_type, nil, []) do
    case section_type do
      :overnight_section -> "Service has ended"
      :no_service_section -> "No service today"
    end
    |> List.wrap()
    |> build_text()
  end

  defp section_text(section_type, nil, [%{long_name: long_name}]) do
    section_text =
      case section_type do
        :overnight_section -> "service has ended."
        :no_service_section -> "has no service today."
      end

    build_text([long_name, section_text])
  end

  defp section_text(section_type, nil, [%{type: type, long_name: long_name} | _]) do
    route_name =
      cond do
        type == :bus -> "Bus"
        type == :cr -> "Commuter Rail"
        type == :ferry -> "Ferry"
        true -> long_name
      end

    section_text =
      case section_type do
        :overnight_section -> "service has ended."
        :no_service_section -> "has no service today."
      end

    build_text([route_name, section_text])
  end

  defp section_text(section_type, headsign, _routes) do
    section_text =
      case section_type do
        :overnight_section -> "service has ended."
        :no_service_section -> "has no service today."
      end

    build_text([headsign, section_text])
  end
end

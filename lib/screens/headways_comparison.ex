defmodule Screens.HeadwaysComparison do
  @moduledoc """
  Temporary tool for comparing the old stop-based headways with those from the `headways` library.

  Writes a CSV with one row per parent station, set of routes, and direction, replacing a row each
  time that combination is seen again. Only runs when a `:path` is configured.
  """

  use GenServer

  require Logger

  alias Screens.Headways
  alias Screens.Routes.Route
  alias Screens.Stops.Stop

  @header "stop_id,route_ids,direction_id,old_headway,new_headway"
  @old_header "stop_id,route_ids,old_headway,new_headway"

  def start_link(opts \\ []) do
    {name, opts} = Keyword.pop(opts, :name, __MODULE__)
    opts = Keyword.merge(Application.get_env(:screens, __MODULE__, []), opts)

    GenServer.start_link(__MODULE__, opts[:path], name: name)
  end

  @spec record(
          GenServer.server(),
          Stop.id(),
          [Route.id()],
          0 | 1,
          Headways.range() | nil,
          Headways.range() | nil
        ) :: :ok
  def record(server \\ __MODULE__, stop_id, route_ids, direction_id, old_headway, new_headway)

  # Nothing to compare, e.g. bus stops or times of day without headways.
  def record(_server, _stop_id, _route_ids, _direction_id, nil, nil), do: :ok

  def record(server, stop_id, route_ids, direction_id, old_headway, new_headway) do
    # Old headways were never combined across routes, so they don't apply to a set of routes.
    old_headway = if match?([_], route_ids), do: old_headway

    key = {stop_id, Enum.join(route_ids, "|"), to_string(direction_id)}
    GenServer.cast(server, {:record, key, {format(old_headway), format(new_headway)}})
  end

  @impl true
  def init(nil), do: :ignore
  def init(path), do: {:ok, %{path: path, rows: load(path)}}

  @impl true
  def handle_cast(
        {:record, {stop_id, route_ids, _direction_id} = key, values},
        %{path: path, rows: rows} = state
      ) do
    if rows[key] == values do
      {:noreply, state}
    else
      rows = rows |> Map.delete({stop_id, route_ids, "N/A"}) |> Map.put(key, values)

      case write(path, rows) do
        :ok -> {:noreply, %{state | rows: rows}}
        {:error, _reason} -> {:noreply, state}
      end
    end
  end

  defp format(nil), do: "N/A"
  defp format({low, high}), do: "#{low}-#{high}"

  defp load(path) do
    case File.read(path) do
      {:ok, contents} ->
        case String.split(contents, "\n", trim: true) do
          [@header | lines] ->
            Map.new(lines, fn line ->
              [stop_id, route_ids, direction_id, old, new] = String.split(line, ",")
              {{stop_id, route_ids, direction_id}, {old, new}}
            end)

          [@old_header | lines] ->
            Map.new(lines, fn line ->
              [stop_id, route_ids, old, new] = String.split(line, ",")
              {{stop_id, route_ids, "N/A"}, {old, new}}
            end)

          _ ->
            raise "invalid headways comparison CSV header in #{path}"
        end

      {:error, :enoent} ->
        %{}

      {:error, reason} ->
        raise File.Error, reason: reason, action: "read", path: path
    end
  end

  defp write(path, rows) do
    lines =
      rows
      |> Enum.sort()
      |> Enum.map(fn {{stop_id, route_ids, direction_id}, {old, new}} ->
        [stop_id, ",", route_ids, ",", direction_id, ",", old, ",", new, "\n"]
      end)

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, [@header, "\n" | lines]) do
      :ok
    else
      {:error, reason} ->
        Logger.warning("headways_comparison_write_failed reason=#{inspect(reason)}")
        {:error, reason}
    end
  end
end

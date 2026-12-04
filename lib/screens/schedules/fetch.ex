defmodule Screens.Schedules.Fetch do
  @moduledoc """
  Acquires and parses schedules for an explicit service date.

  This module owns the schedule request's relationships.
  It does not select the current service date or manage a parsed schedule store.
  Requests bypass response-body caching; parsed data is cached by the store.
  """

  alias Screens.Schedules.Store
  alias Screens.V2.Departure
  alias Screens.V3Api

  @typep encoded_params :: %{optional(String.t()) => String.t() | integer()}
  @typep validator :: String.t() | nil
  @typep response :: {:ok, term(), validator()} | :not_modified | {:error, term()} | :error
  @typep conditional_get_json_fn :: (String.t(), encoded_params(), validator() -> response())

  @includes ~w[route.line stop trip.route_pattern.representative_trip trip.stops]

  @doc "Acquires schedules, or revalidates a previously loaded dataset."
  @spec fetch(Store.params(), Date.t(), validator(), conditional_get_json_fn()) ::
          Store.fetch_result()
  def fetch(params, service_date, last_modified \\ nil, get_json_fn \\ &V3Api.get_json_uncached/3) do
    encoded_params =
      params
      |> Map.put(:date, service_date)
      |> Map.put(:include, @includes)
      |> Departure.encode_params()

    case get_json_fn.("schedules", encoded_params, last_modified) do
      {:ok, %{"data" => data} = body, modified} when is_list(data) ->
        schedules =
          V3Api.Parser.parse(%{"data" => data, "included" => Map.get(body, "included", [])})

        {:ok, schedules, modified}

      :not_modified when not is_nil(last_modified) ->
        :not_modified

      _ ->
        :error
    end
  rescue
    error ->
      Logster.warning(event: "schedule_fetch_error", error_type: inspect(error.__struct__))
      :error
  end
end

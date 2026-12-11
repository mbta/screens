defmodule Screens.TestSupport.AlertLocationBuilder do
  @moduledoc """
  Provides a function that generates Route structs
  with less boilerplate for testing purposes.
  """
  alias Screens.Alerts.AlertLocation

  def alert_location(opts) do
    %AlertLocation{
      location: opts[:location],
      affected_stops: opts[:affected_stops],
      direction_id: opts[:direction_id]
    }
  end
end

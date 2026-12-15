defmodule ScreensWeb.V2.ScreenControllerTest do
  use ScreensWeb.ConnCase

  alias Screens.Config.ScreenConfig
  alias Screens.Repo

  import Screens.TestSupport.ScreenConfigBuilder

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    :ok
  end

  describe "index/2" do
    test "returns 200", %{conn: conn} do
      screen_config = screen_config(:dup_v2)

      Repo.insert!(%ScreenConfig{
        id: "1401",
        config: screen_config
      })

      assert %{status: 200} = get(conn, "/v2/screen/1401")
    end

    test "identifies the serving build in the page and response headers", %{conn: conn} do
      Repo.insert!(%ScreenConfig{id: "1401", config: screen_config(:dup_v2)})
      build_time = ScreensWeb.Endpoint.build_time()

      conn = get(conn, "/v2/screen/1401")

      assert get_resp_header(conn, "x-screens-build") == [build_time]
      assert html_response(conn, 200) =~ ~s(data-build-time="#{build_time}")
    end
  end
end

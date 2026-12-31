defmodule Screens.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  def start(_type, _args) do
    # List all child processes to be supervised
    children =
      [
        Screens.Repo,
        Screens.Migrate,
        {DNSCluster, query: Application.get_env(:screens, :dns_cluster_query, :ignore)},
        {Screens.Cache.Owner, engine_module: Screens.SignsUiConfig.Cache.Engine},
        {Finch,
         name: Screens.V3Api.Finch, pools: %{default: [size: 100, start_pool_metrics?: true]}},
        Screens.V2.ScreenData.Cache.Store.Adapter,
        Screens.V3Api.Cache.Realtime,
        Screens.V3Api.Cache.Static,
        Screens.Schedules.Store.Cache,
        Screens.LastTrip.Cache,
        # Task supervisor for ScreensByAlert async updates
        {Task.Supervisor, name: Screens.ScreensByAlert.Memcache.TaskSupervisor},
        # ScreensByAlert server process
        Screens.ScreensByAlert,
        # Task supervisor for ScreensByAlert self-refresh jobs
        {Task.Supervisor, name: Screens.ScreensByAlert.SelfRefreshRunner.TaskSupervisor},
        # ScreensByAlert self-refresh job runner
        self_refresh_runner_child(),
        backup_runner_task_supervisor_child(),
        {Task.Supervisor, name: Screens.DeviceMonitor.Supervisor},
        Screens.DeviceMonitor,
        Screens.Telemetry,
        headways_child(),
        {Phoenix.PubSub, name: ScreensWeb.PubSub},
        ScreensWeb.Endpoint
      ]
      |> Enum.reject(&is_nil/1)

    _ = LoggerBackends.add(Sentry.LoggerBackend)

    :ok = Logster.attach_phoenix_logger()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Screens.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  def config_change(changed, _new, removed) do
    ScreensWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  if Mix.env() == :test do
    defp self_refresh_runner_child, do: nil
  else
    defp self_refresh_runner_child do
      {Screens.ScreensByAlert.SelfRefreshRunner, name: Screens.ScreensByAlert.SelfRefreshRunner}
    end
  end

  defp backup_runner_task_supervisor_child do
    if Application.get_env(:screens, Screens.Config.Backup)[:enabled],
      do: {Highlander, Screens.Config.Backup.Runner}
  end

  if Mix.env() == :test do
    defp headways_child,
      do: {Headways, schedule_provider: Screens.Headways.ScheduleProvider, refresh: false}
  else
    defp headways_child, do: {Headways, schedule_provider: Screens.Headways.ScheduleProvider}
  end
end

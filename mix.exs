defmodule Screens.MixProject do
  use Mix.Project

  def project do
    [
      app: :screens,
      version: "0.1.0",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      dialyzer: [
        plt_add_deps: :app_tree,
        flags: [
          :unmatched_returns
        ]
      ],
      test_coverage: [tool: LcovEx],
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    apps = [:logger, :runtime_tools]

    apps =
      case Mix.env() do
        :prod -> [:ehmon | apps]
        :test -> [:credo | apps]
        _ -> apps
      end

    [
      mod: {Screens.Application, []},
      extra_applications: apps
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp aliases do
    [
      "credo.ci": "credo --strict --checks-without-tag formatter",
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "ecto.setup": ["ecto.create", "ecto.migrate"],
      "ecto.reset": ["ecto.drop", "ecto.setup"]
    ]
  end

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:aja, "~> 0.7.0"},
      {:corsica, "~> 2.1"},
      {:datix, "~> 0.3"},
      {:dns_cluster, "~> 0.3.0"},
      {:ecto_sql, "~> 3.12"},
      {:ex_aws, "~> 2.7"},
      {:ex_aws_polly, "~> 0.5.0"},
      {:ex_aws_rds, "~> 2.0.2"},
      {:ex_aws_s3, "~> 2.5"},
      {:ex_cldr_messages, "~> 2.0"},
      {:gettext, "~> 1.1.0"},
      {:guardian, "~> 2.5.0"},
      {:headways, github: "mbta/headways", branch: "rs/feat/schedule-provider"},
      {:highlander, "~> 0.2.1"},
      {:jason, "~> 1.0"},
      {:logster, "~> 2.0.0-rc.5"},
      {:logger_backends, "~> 1.0"},
      {:memcachex, "~> 0.5.5"},
      {:nebulex, "~> 3.0.2"},
      {:nebulex_distributed, "~> 3.0"},
      {:nebulex_local, "~> 3.0.0"},
      {:phoenix, "~> 1.8.7"},
      {:phoenix_html, "~> 4.0"},
      {:phoenix_html_helpers, "~> 1.0"},
      {:phoenix_live_dashboard, "~> 0.9.0"},
      {:phoenix_pubsub, "~> 2.0"},
      {:phoenix_view, "~> 2.0"},
      {:plug_cowboy, "~> 2.6"},
      {:postgrex, "~> 0.19"},
      {:recon, "~> 2.5.6"},
      {:remote_ip, "~> 1.2"},
      {:req, "~> 0.7.3"},
      {:screens_config, github: "mbta/screens-config-lib"},
      {:sentry, "~> 14.1.0"},
      {:ssl_verify_fun, "~> 1.1"},
      {:sweet_xml, "~> 0.7.0"},
      {:telemetry, "~> 1.2"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:tz, "~> 0.28"},
      {:ueberauth, "~> 0.10"},
      {:ueberauth_fake_oidcc,
       github: "skyqrose/ueberauth_fake_oidcc", tag: "v0.1.2", only: [:dev, :test]},
      {:ueberauth_oidcc, "~> 0.4"},
      {:unrooted_polytree, "0.1.1"}
    ] ++ dev_deps() ++ prod_deps()
  end

  defp dev_deps do
    [
      {:credo, "~> 1.7.17", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4.3", only: [:dev, :test], runtime: false},
      {:lcov_ex, "~> 0.2", only: [:dev, :test], runtime: false},
      {:mox, "~> 1.0", only: :test},
      {:phoenix_live_reload, "~> 1.3", only: :dev},
      {:stream_data, "~> 1.1", only: :test}
    ]
  end

  defp prod_deps do
    [
      {:ehmon, github: "mbta/ehmon", only: :prod}
    ]
  end
end

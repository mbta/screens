defmodule Screens.Config.Backup.Store.Local do
  @moduledoc """
  Functions to work with a local copy of the screen configs backup.
  """

  @behaviour Screens.Config.Backup.Store

  # Arbitrary limit for number of backup JSON files to keep locally.
  @max_local_backups 30

  @impl true
  def fetch_latest(_environment_name) do
    case File.read(backup_path()) do
      {:ok, contents} -> {:ok, contents}
      {:error, _} -> :error
    end
  end

  @impl true
  def fetch_daily(environment, date) do
    case File.read(Path.join(daily_directory(environment), "#{date}.json")) do
      {:ok, contents} -> {:ok, contents}
      {:error, _} -> :error
    end
  end

  @impl true
  def list_daily(environment) do
    dates =
      daily_directory(environment)
      |> Path.join("*.json")
      |> Path.wildcard()
      |> Enum.map(&(&1 |> Path.basename() |> Path.rootname()))

    {:ok, dates}
  end

  @impl true
  def put_latest(file_contents) do
    path = backup_path()

    write(path, file_contents)
  end

  @impl true
  def put_daily(file_contents, date) do
    directory = daily_directory(Application.get_env(:screens, :environment_name))
    path = Path.join(directory, "#{date}.json")

    # Log warnings if old backups fail to be removed, but don't stop the process
    :ok = prune_old_backups(directory)

    write(path, file_contents)
  end

  defp write(path, file_contents) do
    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, file_contents) do
      :ok
    else
      {:error, _} -> :error
    end
  end

  # In deployed environments, we automatically prune old backups using S3 lifecycle policies.
  # To keep local backups manageable as well, we need to manually prune them.
  @spec prune_old_backups(String.t()) :: :ok
  defp prune_old_backups(directory) do
    directory
    |> Path.join("*.json")
    |> Path.wildcard()
    |> Enum.flat_map(fn file ->
      case File.stat(file, time: :posix) do
        {:ok, %File.Stat{type: :regular, mtime: mtime}} -> [{file, mtime}]
        _ -> []
      end
    end)
    |> Enum.sort_by(fn {_file, mtime} -> mtime end, :desc)
    |> Enum.drop(@max_local_backups)
    |> Enum.each(fn {file, _mtime} ->
      case File.rm(file) do
        :ok ->
          {:cont, :ok}

        {:error, reason} ->
          Logster.warning("Failed to remove old backup #{file}: #{inspect(reason)}")
          {:cont, :ok}
      end
    end)
  end

  defp backup_path do
    Path.join([
      :code.priv_dir(:screens),
      Application.get_env(:screens, __MODULE__)[:local_backup_path]
    ])
  end

  defp daily_directory(environment) do
    Path.join([Path.dirname(backup_path()), "backups", environment])
  end
end

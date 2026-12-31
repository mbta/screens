defmodule Screens.HeadwaysComparisonTest do
  use ExUnit.Case, async: true

  alias Screens.HeadwaysComparison

  @tag :tmp_dir
  test "keeps separate rows per direction and replaces only the matching row", %{tmp_dir: dir} do
    path = Path.join(dir, "comparison.csv")
    {:ok, pid} = start_supervised({HeadwaysComparison, path: path, name: nil})

    HeadwaysComparison.record(pid, "place-pktrm", ["Red"], 0, {7, 9}, {4, 5})
    HeadwaysComparison.record(pid, "place-pktrm", ["Red"], 1, {7, 9}, {5, 6})
    HeadwaysComparison.record(pid, "place-pktrm", ["Red"], 0, {7, 9}, {3, 5})
    :sys.get_state(pid)

    assert File.read!(path) == """
           stop_id,route_ids,direction_id,old_headway,new_headway
           place-pktrm,Red,0,7-9,3-5
           place-pktrm,Red,1,7-9,5-6
           """

    :ok = stop_supervised(HeadwaysComparison)
    {:ok, pid} = start_supervised({HeadwaysComparison, path: path, name: nil})
    HeadwaysComparison.record(pid, "place-pktrm", ["Red"], 1, {7, 9}, {6, 8})
    :sys.get_state(pid)

    assert File.read!(path) == """
           stop_id,route_ids,direction_id,old_headway,new_headway
           place-pktrm,Red,0,7-9,3-5
           place-pktrm,Red,1,7-9,6-8
           """
  end

  @tag :tmp_dir
  test "preserves old-format rows until the station and route are recorded", %{tmp_dir: dir} do
    path = Path.join(dir, "comparison.csv")

    File.write!(path, """
    stop_id,route_ids,old_headway,new_headway
    place-pktrm,Red,7-9,N/A
    place-state,Orange,5-6,4-6
    """)

    {:ok, pid} = start_supervised({HeadwaysComparison, path: path, name: nil})
    HeadwaysComparison.record(pid, "place-pktrm", ["Red"], 1, {7, 9}, {4, 5})
    :sys.get_state(pid)

    assert File.read!(path) == """
           stop_id,route_ids,direction_id,old_headway,new_headway
           place-pktrm,Red,1,7-9,4-5
           place-state,Orange,N/A,5-6,4-6
           """
  end
end

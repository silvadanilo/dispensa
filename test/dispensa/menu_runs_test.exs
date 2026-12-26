defmodule Dispensa.MenuRunsTest do
  use ExUnit.Case, async: true
  alias Dispensa.MenuRuns

  test "only overlapping calls for the same key share the computation" do
    key = make_ref()
    owner = start_owner(key)
    waiter = join(key)
    assert MenuRuns.run(make_ref(), fn -> :independent end) == :independent
    send(owner.pid, :finish)
    assert Task.await(owner) == :menu
    assert Task.await(waiter) == :menu
    assert MenuRuns.run(key, fn -> :fresh end) == :fresh
  end

  test "a waiting page takes over when the first page closes" do
    key = make_ref()
    owner = start_owner(key)
    waiter = join(key)
    Task.shutdown(owner, :brutal_kill)
    assert Task.await(waiter) == :recomputed
  end

  test "a caught error releases the key even when the owner stays alive" do
    key = make_ref()
    assert_raise RuntimeError, fn -> MenuRuns.run(key, fn -> raise "interrupted" end) end
    assert MenuRuns.run(key, fn -> :fresh end) == :fresh
  end

  defp start_owner(key) do
    parent = self()

    task =
      Task.async(fn ->
        MenuRuns.run(key, fn ->
          send(parent, {:started, key})

          receive do
            :finish -> :menu
          end
        end)
      end)

    assert_receive {:started, ^key}, 2000
    task
  end

  defp join(key) do
    task = Task.async(fn -> MenuRuns.run(key, fn -> :recomputed end) end)
    wait_for_join(key, 500)
    task
  end

  defp wait_for_join(_, 0), do: flunk("second page did not join")

  defp wait_for_join(key, attempts) do
    case :sys.get_state(MenuRuns)[key] do
      {_, _, [_]} ->
        :ok

      _ ->
        Process.sleep(2)
        wait_for_join(key, attempts - 1)
    end
  end
end

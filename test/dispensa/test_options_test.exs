defmodule Dispensa.TestOptionsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{AiClient, FakeAi, Menu, RuntimeOptions, TestOptions}

  test "runtime overrides follow the test's callers but are invisible to unrelated processes" do
    assert RuntimeOptions.get(Menu, :steps) == 600
    TestOptions.put(Menu, steps: 123)
    FakeAi.simulate(FakeAi.answer(%{}), key: "test-local")

    inherited =
      Task.async(fn ->
        {RuntimeOptions.get(Menu, :steps), RuntimeOptions.get(AiClient, :api_key)}
      end)

    assert Task.await(inherited) == {123, "test-local"}

    parent = self()

    spawn(fn ->
      send(
        parent,
        {:unrelated, RuntimeOptions.get(Menu, :steps), RuntimeOptions.get(AiClient, :api_key),
         RuntimeOptions.get(AiClient, :transport).("https://example.org", [], "", "")}
      )
    end)

    assert_receive {:unrelated, 600, nil, {:connect_error, :test_transport_not_configured}}, 1_000
  end
end

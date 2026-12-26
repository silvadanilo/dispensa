defmodule Dispensa.DeckTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Deck, Kitchen, Kitchens, Planner, Stores}

  @today ~D[2027-01-11]
  @stores ["Lidl", "Esselunga"]

  setup_all do
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => @stores}, @today)
    %{foods: Kitchen.catalog("catalog"), body: body}
  end

  defp fill(c, body, queue \\ []), do: Deck.fill(queue, body, c.foods, @today)

  # The first cards, voting each one.
  defp vote(c, body, count, vote) do
    {seen, body, _queue} =
      Enum.reduce(1..count, {[], body, []}, fn _, {seen, body, queue} ->
        [id | rest] = fill(c, body, queue)
        body = put_in(body, ["ratings", id], vote.(c.foods[id]))
        {[id | seen], body, rest}
      end)

    {seen, body}
  end

  defp family(c, id), do: Bands.info(c.foods[id]).family

  test "shows products of the shops that are eaten as they are", c do
    {ids, _} = vote(c, c.body, 60, fn _ -> 3 end)
    assert length(Enum.uniq(ids)) == 60

    for id <- ids do
      food = c.foods[id]
      assert Planner.suggestible_food?(id, food)
      assert Deck.role?(Bands.info(food).role)
      refute Stores.outside?(food, @stores)
    end

    for role <- ~w(oil tomato_passata pasta rice dry_lentils chickpea_flour seeds sauce)a,
        do: refute(Deck.role?(role))
  end

  test "never offers what is voted, avoided, skipped or personal", c do
    [first, second | _] = fill(c, c.body)
    refute first in fill(c, put_in(c.body, ["ratings", first], 1))

    tofu = put_in(c.body, ["plan", "avoid"], ["soia"])
    refute Enum.any?(fill(c, tofu), &(Bands.info(c.foods[&1]).role == :tofu))

    skipped = Deck.skip(c.body, first, @today)
    refute first in fill(c, skipped)
    assert second in fill(c, skipped)
    refute first in Deck.fill([], skipped, c.foods, Date.add(@today, 29))
    assert first in Deck.fill([], skipped, c.foods, Date.add(@today, 30))

    # The next skip forgets the expired ones.
    later = Deck.skip(skipped, second, Date.add(@today, 40))
    assert Map.keys(later["skipped"]) == [second]

    personal = Map.put(c.foods[first], "id", "my-1")
    foods = %{"my-1" => personal}
    assert Deck.fill([], c.body, foods, @today) == []
  end

  test "a product of another shop appears only while it is at home", c do
    {id, food} =
      Enum.find(c.foods, fn {id, food} ->
        Planner.suggestible_food?(id, food) and Bands.info(food).role == :tofu and
          Bands.info(food).eligible and Stores.outside?(food, @stores)
      end)

    foods = %{id => food}
    assert Deck.fill([], c.body, foods, @today) == []
    assert Deck.fill([], put_in(c.body, ["stock", id], 100), foods, @today) == [id]
  end

  test "goes through different kinds first, and votes move the kinds", c do
    [id | _] = queue = fill(c, c.body)
    kinds = Enum.map(queue, &family(c, &1))
    assert kinds == Enum.uniq(kinds)

    kind = family(c, id)
    wait = fn vote -> c |> next(id, vote) |> Enum.find_index(&(family(c, &1) == kind)) end
    [liked, neutral, refused] = Enum.map([5, 3, 1], wait)
    assert is_integer(liked) and is_integer(neutral)
    assert liked < neutral
    assert is_nil(refused) or neutral < refused
  end

  # The cards after one vote on the first; the others are left aside.
  defp next(c, id, vote) do
    start = put_in(c.body, ["ratings", id], vote)

    Stream.unfold(start, fn body ->
      ids = fill(c, body)
      {ids, Enum.reduce(ids, body, &Deck.skip(&2, &1, @today))}
    end)
    |> Stream.take(80)
    |> Stream.concat()
  end

  test "the queue keeps its order while it is long enough", c do
    [first | rest] = queue = fill(c, c.body)
    assert fill(c, c.body, queue) == queue
    assert fill(c, put_in(c.body, ["ratings", first], 4), queue) == rest
    assert [last | _] = Enum.reverse(rest)
    assert [^last | more] = fill(c, c.body, [last])
    assert length(more) == 5 and last not in more
  end
end

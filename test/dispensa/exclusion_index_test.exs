defmodule Dispensa.ExclusionIndexTest do
  use ExUnit.Case, async: true
  alias Dispensa.{ExclusionIndex, Kitchen, Plan}

  test "whole words, inflections and separators agree with the label expression" do
    texts = %{
      "a" => "soia e funghi, soia",
      "b" => "fungo secco, soialatte",
      "c" => "funghetti alla soia",
      "d" => "soia2 funghi1",
      "e" => "olio_di_palma e farina 00",
      "f" => "latte di soia",
      "g" => "verdure sott’olio",
      "h" => "latte in polvere di soia",
      "i" => "olio di semi di girasole¹",
      "j" => "semi di girasole e semi di lino"
    }

    index = ExclusionIndex.build(texts)

    for {word, stems} <- [
          {"soia", ["soia"]},
          {"fungo", ["fung"]},
          {"funghi", ["fungh"]},
          {"00", ["00"]},
          {"olio palma", ["olio", "palm"]},
          {"latte soia", ["latt", "soia"]},
          {"so", ["so"]},
          {"semi di girasole", ["semi", "di", "girasol"]}
        ] do
      expected =
        for {id, text} <- texts, Plan.mentions?([text], [word]), into: MapSet.new(), do: id

      assert ExclusionIndex.matches(index, stems, &Plan.mentions?([&1], [word])) == expected
    end
  end

  test "dictionary bounds and oversized labels keep exact matches" do
    long = String.duplicate("x ", 32_768) <> "zucca"
    index = ExclusionIndex.build(%{1 => "aglio", 2 => "zucca", 3 => long})

    for {stem, expected} <- [{"a", []}, {"agli", [1]}, {"zucc", [2, 3]}, {"zzz", []}] do
      assert ExclusionIndex.matches(index, [stem], &Plan.mentions?([&1], [stem])) ==
               MapSet.new(expected)
    end
  end

  test "direct checks match the full index for base, edited, missing and private labels" do
    foods = Kitchen.catalog("catalog")
    terms = ["soia", "funghi", "olio di palma", "grano saraceno", "anacardi"]
    full = Plan.containing(foods, terms)
    {yes, no} = Enum.split_with(Map.keys(foods), &(&1 in full))
    [changed, removed | _] = yes
    [added, store | _] = no
    sample = Map.take(foods, Enum.take(yes, 35) ++ Enum.take(no, 35))

    assert Plan.containing(sample, terms) ==
             MapSet.intersection(full, MapSet.new(Map.keys(sample)))

    edited =
      sample
      |> Map.delete(removed)
      |> Map.put(changed, Map.put(foods[added], "id", changed))
      |> put_in([added, "ingredients"], "_soia_")
      |> put_in([store, "store"], "Esempio")
      |> Map.put("my-a", %{"id" => "my-a", "name" => "Prova", "ingredients" => "olio di palma"})
      |> Map.put("my-b", %{
        "id" => "my-b",
        "name" => "Prova",
        "ingredients" => "",
        "evidence" => "label"
      })

    result = Plan.containing(edited, terms)
    assert added in result and "my-a" in result and "my-b" in result
    refute changed in result or removed in result or store in result

    direct =
      edited
      |> Enum.chunk_every(12)
      |> Enum.map(&Plan.containing(Map.new(&1), terms))
      |> Enum.reduce(&MapSet.union/2)

    assert result == direct
    assert Plan.containing(foods, terms) == full
  end
end

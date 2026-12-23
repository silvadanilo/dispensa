defmodule Dispensa.Repo.Migrations.RestoreOffShops do
  use Ecto.Migration

  @sha256 "42845c2fd22ffe2a867017072bd3d31a370aacdcf4acea1929e4993840c5aea3"

  def up, do: apply_shops(:up)
  def down, do: apply_shops(:down)

  defp apply_shops(direction) do
    data =
      Application.app_dir(:dispensa, "priv/discovery/off-shops-20261222.json") |> File.read!()

    @sha256 = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)

    links =
      for {shop, sources} <- Jason.decode!(data),
          {source, codes} <- sources,
          code <- codes,
          do: {code, source, shop}

    by_code = Enum.group_by(links, &elem(&1, 0))

    # Derive both directions from the immutable snapshot, keeping the original
    # shop order (the first one is the default when opening a draft).
    %{"items" => items} =
      Application.app_dir(:dispensa, "priv/discovery/off-20261222.json.gz")
      |> File.read!()
      |> :zlib.gunzip()
      |> Jason.decode!()

    rows =
      for %{"code" => code, "shops" => original} <- items, additions = by_code[code] do
        stores = for {_, "store", shop} <- additions, direction == :up, do: shop
        hints = for {_, "brand", shop} <- additions, direction == :up, do: shop
        shops = if stores == [], do: original, else: (original -- ["Altro"]) ++ Enum.sort(stores)
        %{code: code, shops: shops, hints: hints}
      end

    652 = length(rows)

    %{num_rows: 652} =
      repo().query!(
        """
        UPDATE off_products AS p
        SET shops = r.shops,
            body = (p.body - 'brand_shops') || jsonb_build_object('shops', r.shops)
                   || CASE WHEN cardinality(r.hints) > 0
                           THEN jsonb_build_object('brand_shops', r.hints) ELSE '{}'::jsonb END
        FROM jsonb_to_recordset($1::jsonb) AS r(code text, shops varchar[], hints text[])
        WHERE p.code = r.code
        """,
        [rows],
        log: false
      )
  end
end

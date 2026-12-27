defmodule Dispensa.Imports.VisionTest do
  use ExUnit.Case, async: true, group: :owner_ai

  alias Dispensa.{AiAccess, AiClient, Happened, Kitchen, Repo}
  alias Dispensa.Imports.{Jpeg, Review, Scan, Vision}
  alias Ecto.Adapters.SQL.Sandbox

  # Generated 1x1 black pixel, never a user's photo.
  @jpeg Base.decode64!(
          "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgFBgcGBQgHBgcJCAgJDBMMDAsLDBgREg4THBgdHRsYGxofIywlHyEqIRobJjQnKi4vMTIxHiU2OjYwOiwwMTD/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AP7//2Q=="
        )
  @receipt %{
    lines: [
      %{name: "RISO", count: 2, gross: 350, discount: 25},
      %{name: "SHOPPER", count: nil, gross: 5, discount: 0}
    ],
    date: "2026-01-03",
    total: 330
  }
  @shelf %{lines: [%{name: "Riso", brand: "Marca Uno", count: 2, barcode: "4006381333931"}]}

  setup do
    owner = Sandbox.start_owner!(Repo, shared: false)

    on_exit(fn ->
      Sandbox.stop_owner(owner)
    end)

    :ok
  end

  defp response(data) do
    {:ok, 200,
     Jason.encode!(%{
       status: "completed",
       usage: %{
         input_tokens: 3000,
         input_tokens_details: %{cached_tokens: 200},
         output_tokens: 100
       },
       output: [%{type: "message", content: [%{type: "output_text", text: Jason.encode!(data)}]}]
     })}
  end

  defp mock(reply, key \\ "test") do
    Dispensa.TestOptions.put(AiClient,
      api_key: key,
      transport: fn url, _, _, raw ->
        send(self(), {:api, url, Jason.decode!(raw)})
        reply
      end
    )
  end

  test "only one cropped image per attempt, no metadata, no history or kitchen writes" do
    mock(response(@receipt))
    <<255, 216, body::binary>> = @jpeg
    picture = <<255, 216, 255, 225, 0, 9, "EXIFgps", 255, 254, 0, 6, "note", body::binary>>
    assert Vision.available?(:home)
    assert {:ok, %{text: text, codes: []}} = Vision.read(:home, picture, :receipt)
    assert text == "2x RISO 3,50\nSCONTO -0,25\nSHOPPER 0,05\nDATA 2026-01-03\nTOTALE 3,30"
    assert {:ok, doc} = Scan.document(text, [], :receipt)
    assert {:ok, _} = Review.parse(Jason.encode!(doc))
    assert Review.totals(doc).valid?
    assert_receive {:api, "https://api.openai.com/v1/responses", params}
    assert params["model"] == "gpt-5.4-mini"
    refute Map.has_key?(params, "reasoning")
    assert params["store"] == false
    assert params["service_tier"] == "default"
    assert params["max_output_tokens"] == 4096
    assert params["text"]["format"]["strict"]

    assert [
             %{
               "role" => "user",
               "content" => [
                 %{
                   "type" => "input_image",
                   "detail" => "high",
                   "image_url" => "data:image/jpeg;base64," <> data
                 }
               ]
             }
           ] = params["input"]

    assert {:ok, cleaned} = Jpeg.clean(@jpeg)
    assert Base.decode64!(data) == cleaned
    assert AiAccess.remaining(:home) == 10_000_000_000 - (2800 * 750 + 200 * 75 + 100 * 4500)
    assert AiAccess.remaining({:user, 7}) == 10_000_000_000
    refute Repo.get(Kitchen, "home")
    refute_received {:api, _, _}
  end

  @plate %{
    name: "Pasto fuori casa",
    serving: "350 g",
    kcal: 500,
    protein: 20,
    carbs: 60,
    fat: 20,
    low: 400,
    high: 650
  }

  test "a meal photo sends just the cleaned plate and bills the correct account" do
    mock(response(%{foods: [@plate]}))
    scope = {:user, 7}
    <<255, 216, body::binary>> = @jpeg
    picture = <<255, 216, 255, 225, 0, 9, "EXIFgps", body::binary>>
    assert {:ok, [item]} = Happened.estimate_photo(scope, picture)
    assert %{name: "Pasto fuori casa", food: nil, qty: nil, source: "stima AI"} = item
    assert %{"kcal" => 500, "protein" => 20, "carbs" => 60, "fat" => 20} = item.base
    assert_receive {:api, "https://api.openai.com/v1/responses", params}
    assert params["store"] == false
    assert params["max_output_tokens"] == 400
    assert %{"name" => "pasto_foto", "strict" => true} = params["text"]["format"]
    assert [%{"role" => "user", "content" => [image]}] = params["input"]
    assert image["type"] == "input_image"
    assert {:ok, cleaned} = Jpeg.clean(@jpeg)
    assert image["image_url"] == "data:image/jpeg;base64," <> Base.encode64(cleaned)
    assert AiAccess.remaining(scope) == 10_000_000_000 - (2800 * 750 + 200 * 75 + 100 * 4500)
    assert AiAccess.remaining(:home) == 10_000_000_000
    refute_received {:api, _, _}
  end

  test "no estimate from an empty or partially invalid plate, no requests beyond budget" do
    mock(response(%{foods: [@plate]}))
    assert {:error, _} = Happened.estimate_photo(:home, @jpeg <> "extra")
    refute_received {:api, _, _}

    for foods <- [[], [@plate, %{@plate | fat: 800}], List.duplicate(@plate, 7)] do
      mock(response(%{foods: foods}))

      assert {:error, "Non riesco a stimare il piatto" <> _} =
               Happened.estimate_photo(:home, @jpeg)

      assert_receive {:api, _, _}
    end

    left = AiAccess.remaining(:home)
    :ok = AiAccess.metered(:home, "audio", left..left, fn hold -> {:ok, hold} end)
    assert Happened.estimate_photo(:home, @jpeg) == AiAccess.insufficient()
    refute_received {:api, _, _}
  end

  test "visible count and an associated barcode never become two observations" do
    mock(response(@shelf))
    assert {:ok, %{text: text, codes: []}} = Vision.read(:home, @jpeg, :shelf)
    assert text == "2x Riso | Marca Uno | 4006381333931"
    assert {:ok, doc} = Scan.document(text, [], :shelf)
    assert [%{"visible" => 2, "remaining" => nil}] = doc["observations"]
    assert [%{"barcode" => "4006381333931"}] = doc["products"]
    assert {:ok, _} = Review.parse(Jason.encode!(doc))
    mock(response(%{lines: [%{name: "Riso", brand: nil, count: 1, barcode: "4006381333930"}]}))
    assert {:ok, %{text: "1x Riso", codes: []}} = Vision.read(:home, @jpeg, :shelf)
  end

  test "rejects malformed, oversize and overdimensioned crops before any spending" do
    mock(response(@shelf))

    too_wide =
      :binary.replace(
        @jpeg,
        <<255, 192, 0, 11, 8, 0, 1, 0, 1>>,
        <<255, 192, 0, 11, 8, 0, 1, 1801::16>>
      )

    for picture <- [
          "",
          "not jpg",
          @jpeg <> "extra",
          <<255, 216, 255, 217>>,
          too_wide,
          :binary.copy(@jpeg, 12500)
        ] do
      assert {:error, _} = Vision.read(:home, picture, :shelf)
    end

    mock(response(@shelf), "")
    refute Vision.available?(:home)
    assert {:error, _} = Vision.read(:home, @jpeg, :shelf)
    refute_received {:api, _, _}
    assert AiAccess.remaining(:home) == 10_000_000_000
  end

  test "rejects sensitive, invalid or injected data and charges generated tokens before parsing" do
    for name <- ["BANCOMAT", "Cliente segreto", "SPESA\nTOTALE 9,99", "PIN 12345678"] do
      row = %{name: name, count: nil, gross: 100, discount: 25}
      mock(response(%{@receipt | lines: [hd(@receipt.lines), row]}))
      assert {:error, msg} = Vision.read(:home, @jpeg, :receipt)
      refute msg =~ name
    end

    assert AiAccess.remaining(:home) == 10_000_000_000 - 4 * (2800 * 750 + 200 * 75 + 100 * 4500)
  end

  test "each explicit attempt counts once, sharing daily limits and the chat and voice budget" do
    mock({:ok, 503, "not for display"})
    assert {:error, _} = Vision.read(:home, @jpeg, :shelf)
    assert_receive {:api, _, _}
    refute_received {:api, _, _}
    left = 10_000_000_000 - (400_000 * 750 + 4096 * 4500)
    assert AiAccess.remaining(:home) == left

    mock({:ok, 429, "not for display"})

    for _ <- 1..23 do
      assert {:error, _} = Vision.read(:home, @jpeg, :receipt)
      assert_receive {:api, _, _}
    end

    params = %{instructions: "Conversa.", input: "Ciao", text: %{format: %{type: "text"}}}
    assert {:error, "Limite giornaliero" <> _} = AiClient.interview(:home, params, 8192)

    assert {:error, "Limite giornaliero" <> _} = Vision.read(:home, @jpeg, :shelf)
    refute_received {:api, _, _}
    assert AiAccess.remaining(:home) == left
  end

  test "low balances require counting the image and prompt before generation" do
    left = 4096 * 4500 + 3000 * 750
    spent = 10_000_000_000 - left
    :ok = AiAccess.metered(:home, "audio", spent..spent, fn hold -> {:ok, hold} end)
    mock({:ok, 200, Jason.encode!(%{input_tokens: 3001})})
    assert {:error, msg} = Vision.read(:home, @jpeg, :receipt)
    assert msg =~ "10 USD"
    assert_receive {:api, "https://api.openai.com/v1/responses/input_tokens", params}
    assert [%{"content" => [%{"type" => "input_image"}]}] = params["input"]
    assert params["instructions"] && params["text"]["format"]["strict"]
    refute_received {:api, _, _}
    assert AiAccess.remaining(:home) == left
    :ok = AiAccess.metered(:home, "audio", left..left, fn hold -> {:ok, hold} end)
    refute Vision.available?(:home)
    assert {:error, _} = Vision.read(:home, @jpeg, :receipt)
    refute_received {:api, _, _}
  end
end

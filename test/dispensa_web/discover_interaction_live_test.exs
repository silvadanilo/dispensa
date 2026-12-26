defmodule DispensaWeb.DiscoverInteractionLiveTest do
  @moduledoc "The proposal sheet's events and rendering with controlled search results."
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Discover, Kitchen, Kitchens, Offers, Tools}
  @endpoint DispensaWeb.Endpoint

  setup do
    Mimic.verify_on_exit!()

    Mimic.stub(Offers, :find, fn _, _, slot, _, _, _, ask ->
      %{
        saved: [],
        home: [],
        longer: [],
        book: [],
        shop: if(ask.home, do: [], else: [dish(slot, "Elenco", 1)])
      }
    end)

    Kitchens.isolated_live()
  end

  defp dish(slot, title, index) do
    id = "prova-#{slot}-#{index}"

    %{
      meal: %{"id" => id},
      recipe: %{
        "id" => id,
        "name" => "#{title} #{index}",
        "items" => %{"banana" => 100},
        "slots" => [slot],
        "mode" => "instant",
        "total" => 5
      },
      why: nil,
      fits_time?: true,
      minutes: 5,
      hands: 5,
      rest: nil,
      unknown_tools: [],
      missing: [],
      leftovers: []
    }
  end

  defp answer(slot, intent, history \\ true) do
    title = %{new: "Nuova idea", safe: "Idea sicura", surprise: "Sorpresa"}[intent]
    {:ok, %{dishes: Enum.map(1..3, &dish(slot, title, &1)), history: history}}
  end

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp open(conn, date, name \\ "merenda") do
    {:ok, view, _} = live(conn, "/?giorno=#{date}&pasto=#{name}")
    Mimic.allow(Discover, self(), view.pid)
    Mimic.allow(Offers, self(), view.pid)
    view
  end

  defp sheet(view) do
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    view
  end

  defp discover(view, intent \\ "Fammi scoprire") do
    view |> element(".intents button", intent) |> render_click()
    render_async(view, 30_000)
    view
  end

  defp press(view, text), do: view |> element(".proposal button", text) |> render_click()

  defp name(view),
    do:
      view |> element("#proposta-nome") |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()

  test "one after the other to the last, back to the first and to the lists", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    test = self()

    Mimic.stub(Discover, :find, fn _, ^today, "snack", _, _, ^today, intent, _ ->
      send(test, {:intent, intent})
      answer("snack", intent)
    end)

    view = conn |> open(today) |> sheet() |> discover()
    assert_receive {:intent, :new}, 5_000
    first = name(view)

    names =
      Stream.repeatedly(fn ->
        if has_element?(view, "#proposta-nome"),
          do: tap(name(view), fn _ -> press(view, "Un’altra idea") end)
      end)
      |> Enum.take_while(& &1)

    assert names == ["Nuova idea 1", "Nuova idea 2", "Nuova idea 3"]
    assert has_element?(view, ".proposal", "Le idee così sono finite.")
    press(view, "Rivedile dall’inizio")
    assert name(view) == first
    press(view, "Torna all’elenco")
    render_async(view, 30_000)
    assert has_element?(view, "#idee .idea", "Elenco 1")
    refute has_element?(view, ".proposal")
    view |> element(".intents button", "Sorprendimi") |> render_click()
    view |> element(".intents button", "Vai sul sicuro") |> render_click()
    render_async(view, 30_000)
    assert_receive {:intent, :safe}, 5_000
    assert has_element?(view, ".intents [aria-pressed=true]", "Vai sul sicuro")
    assert has_element?(view, "#proposta-nome", "Idea sicura 1")
  end

  test "nothing is known of who never voted", %{scope: scope, conn: conn, today: today} do
    ready(scope)

    Mimic.expect(Discover, :find, fn _, ^today, "breakfast", _, _, ^today, :safe, _ ->
      answer("breakfast", :safe, false)
    end)

    view = conn |> open(today, "colazione") |> sheet() |> discover("Vai sul sicuro")
    assert has_element?(view, ".proposal", "Vota i piatti")
    refute has_element?(view, ".proposal", ~r/Hai (votato|mangiato)/)
    refute has_element?(view, ".proposal button", "dopo cena")
  end

  test "why there is no dish, and what can be done", %{scope: scope, conn: conn, today: today} do
    ready(scope, &Map.put(&1, "home_only", true))

    Mimic.expect(Discover, :find, 3, fn body, ^today, "snack", _, _, ^today, :new, options ->
      case {options[:home], Tools.get(body)["frullatore"]} do
        {true, nil} -> {:none, :home}
        {false, nil} -> answer("snack", :new)
        {true, false} -> {:none, {:tools, ["frullatore"]}}
      end
    end)

    view = conn |> open(today) |> sheet() |> discover()
    assert has_element?(view, ".proposal", "Con quello che hai in casa")
    press(view, "Guarda anche con qualcosa da comprare")
    render_async(view, 30_000)
    assert has_element?(view, "#proposta-nome", "Nuova idea 1")

    doc = Kitchen.load(scope)
    body = doc.body |> Map.put("home_only", true) |> Tools.put("frullatore", false)
    assert {:ok, _} = Kitchen.save(doc, body)

    view = conn |> open(today) |> sheet() |> discover()
    assert has_element?(view, ".proposal", "Senza frullatore")
    assert has_element?(view, ".proposal a[href='/impostazioni#attrezzatura']")

    view = conn |> open(Date.add(today, -3)) |> sheet()
    refute has_element?(view, ".intents")
    render_click(view, "discover", %{"intent" => "new"})
    refute has_element?(view, ".proposal")
  end

  test "closing leaves the week and an answer that arrives afterwards is dropped", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    test = self()

    Mimic.expect(Discover, :find, fn _, ^today, "snack", _, _, ^today, :surprise, _ ->
      send(test, {:search_started, self()})

      receive do
        :finish -> answer("snack", :surprise)
      end
    end)

    before = Kitchen.load(scope)
    view = conn |> open(today) |> sheet()
    view |> element(".intents button", "Sorprendimi") |> render_click()
    assert_receive {:search_started, task}, 5_000
    assert has_element?(view, ".proposal[aria-busy=true]", "Cerco un’idea")
    monitor = Process.monitor(task)
    view |> element("#idee .close") |> render_click()
    refute has_element?(view, "#idee")
    send(task, :finish)
    assert_receive {:DOWN, ^monitor, :process, ^task, _}, 5_000
    render_async(view, 30_000)
    refute has_element?(view, "#idee")
    for event <- ~w(proposal-take proposal-next proposal-keep), do: render_click(view, event, %{})
    assert Kitchen.load(scope) == before
    sheet(view)
    refute has_element?(view, ".proposal")
    assert has_element?(view, ".intents [aria-pressed=false]", "Sorprendimi")
  end
end

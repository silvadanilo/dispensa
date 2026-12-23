defmodule DispensaWeb.InventionLiveTest do
  use ExUnit.Case, async: false
  import Dispensa.FakeAi
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Invention, Kitchen, Kitchens, Repo, Talk}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in(), tomorrow: Date.add(Display.today_in_rome(), 1)}
  end

  defp body, do: Kitchen.load(:home).body

  defp ready(stock \\ %{"tofu-affumicato" => 180, "sedanini" => 30}),
    do: Kitchens.ready(:home, &(&1 |> Kitchens.with_menu() |> Map.put("stock", stock)))

  defp open(conn, date, slot \\ "cena") do
    {:ok, view, _} = live(conn, "/inventa?giorno=#{date}&pasto=#{slot}")
    view
  end

  defp start(view) do
    view |> form("#consenso", %{"share" => "yes"}) |> render_submit()
    view
  end

  defp say(view, text) do
    view |> form("#message-form", text: text) |> render_submit()
    render_async(view, 5_000)
  end

  test "from the meal to three dishes, a correction and the calendar", %{
    conn: conn,
    tomorrow: day
  } do
    simulate(invents())
    ready()
    {:ok, today, _} = live(conn, "/?giorno=#{day}&pasto=cena")
    assert has_element?(today, "a[href='/inventa?giorno=#{day}&pasto=cena']", "Inventa un piatto")

    view = open(conn, day)
    # Nothing leaves before the consent.
    render_submit(view, "say", %{"text" => "Ciao"})
    refute_received {:request, _, _, _, _}
    start(view)

    view |> element(".composer .chip", "Proponimi tre piatti") |> render_click()
    render_async(view, 5_000)
    html = render(view)
    assert length(Regex.scan(~r/class="dish"/, html)) == 3
    assert has_element?(view, ".dish", "da comprare")
    assert has_element?(view, ".composer .chip", "Più veloce")

    simulate(invents([invented(%{"nome" => "Tofu croccante"})], "Eccolo."))
    say(view, "Il secondo più croccante")
    assert has_element?(view, ".mine", "Il secondo più croccante")

    # Closing the page loses nothing.
    view = open(conn, day)
    before = Kitchens.meal(body(), day, "dinner")
    assert has_element?(view, ".dish h2", "Tofu croccante")

    view
    |> element(".dish:has(h2) button[phx-value-id='#{id("Tofu croccante")}']")
    |> render_click()

    {path, _} = assert_redirect(view)
    assert path == "/?giorno=#{day}&pasto=cena"

    meal = Kitchens.meal(body(), day, "dinner")
    refute meal["id"] == before["id"]
    assert %{"items" => %{"tofu-affumicato" => 180, "sedanini" => 60}, "pin" => true} = meal
    assert body()["recipes"][meal["id"]]["mode"] == "manual"

    {:ok, today, _} = live(conn, path)
    assert has_element?(today, ".why button", "Tofu croccante")
    today |> element(".why button") |> render_click()
    assert has_element?(today, "#ricetta .steps", "limone")
    assert has_element?(today, "#ricetta .steps", "Dora il tofu")
  end

  defp id(name) do
    Invention.load(:home).body["messages"]
    |> Enum.flat_map(&(&1["dishes"] || []))
    |> Enum.find_value(&(&1["name"] == name && &1["id"]))
  end

  test "a failed answer can be asked again, and the message is kept", %{conn: conn, tomorrow: day} do
    simulate({:error, :timeout})
    ready()
    view = conn |> open(day) |> start()
    say(view, "Parto dal tofu")
    assert has_element?(view, "#m-errore")
    assert has_element?(view, ".mine", "Parto dal tofu")

    simulate(invents())
    view |> element("#m-errore button") |> render_click()
    render_async(view, 5_000)
    refute has_element?(view, "#m-errore")
    assert has_element?(view, ".dish")

    view |> element("button[aria-label=Opzioni]") |> render_click()
    view |> element("#opzioni button[phx-click=delete]") |> render_click()
    assert has_element?(view, "#consenso")
    assert Invention.load(:home).body["messages"] == []
  end

  test "an answer that arrives while the page is closed is found", %{conn: conn, tomorrow: day} do
    simulate(invents())
    ready()
    conn |> open(day) |> start()
    doc = Invention.load(:home)
    {:ok, chat} = Talk.add_user(doc.body, "Tre idee")
    {:ok, doc} = Talk.save(doc, chat)
    view = open(conn, day)
    assert has_element?(view, "#m-attesa")
    message = %{"role" => "assistant", "text" => "Eccomi.", "chips" => []}
    {:ok, _} = Talk.answer(doc, :invention, fn -> {:ok, Talk.append(doc.body, message)} end)
    render(view)
    refute has_element?(view, "#m-attesa")
    assert has_element?(view, ".theirs", "Eccomi.")
  end

  test "a logged meal is safe, and only main meals to come are invented", %{
    conn: conn,
    tomorrow: day
  } do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start()
    say(view, "Tre idee")

    doc = Kitchen.load(:home)
    key = Kitchen.key({Date.day_of_week(day) - 1, "dinner"})
    path = ["weeks", Kitchen.week_id(day), "meals", key, "done"]
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, path, true))
    saved = Kitchens.meal(body(), day, "dinner")
    dish = id("Pasta golosa")

    # An old page cannot overwrite it, and a new one offers no button.
    render_click(view, "choose", %{"id" => dish})
    assert Kitchens.meal(body(), day, "dinner") == saved
    view = open(conn, day)
    refute has_element?(view, ".dish button[phx-click=choose]")
    refute has_element?(view, "#message-form")
    render_click(view, "choose", %{"id" => dish})
    assert Kitchens.meal(body(), day, "dinner") == saved

    assert {:error, {:live_redirect, %{to: "/inventa" <> _}}} =
             live(conn, "/inventa?giorno=#{Date.add(day, -5)}&pasto=cena")

    {:ok, view, _} = live(conn, "/?giorno=#{day}&pasto=colazione")
    refute has_element?(view, "a", "Inventa un piatto")
  end

  test "an old proposal follows the choices of now", %{conn: conn, tomorrow: day} do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start()
    say(view, "Tre idee")
    dish = id("Pasta golosa")
    before = Kitchens.meal(body(), day, "dinner")
    button = ".dish button[phx-click=choose]"
    assert has_element?(view, button)

    change = fn change ->
      doc = Kitchen.load(:home)
      {:ok, _} = Kitchen.save(doc, change.(doc.body))
      view = open(conn, day)
      refute has_element?(view, button)
      render_click(view, "choose", %{"id" => dish})
      assert Kitchens.meal(body(), day, "dinner") == before
      view
    end

    # The dish needs more pasta than there is.
    view = change.(&Map.put(&1, "home_only", true))
    assert has_element?(view, ".dish .caution", "manca qualcosa in casa")
    refused = &Map.merge(&1, %{"home_only" => false, "ratings" => %{"sedanini" => 1}})
    assert has_element?(change.(refused), ".dish .caution", "hai escluso")
    avoided = &put_in(Map.put(&1, "ratings", %{}), ["plan", "avoid"], ["tofu"])
    assert has_element?(change.(avoided), ".dish .caution", "hai escluso")
  end

  test "after midnight the meal of yesterday does not change", %{conn: conn, tomorrow: day} do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start()
    say(view, "Tre idee")
    yesterday = Date.add(day, -2)
    before = body()

    :sys.replace_state(view.pid, fn state ->
      update_in(state.socket, &Phoenix.Component.assign(&1, date: yesterday))
    end)

    render_click(view, "choose", %{"id" => id("Pasta golosa")})
    assert body() == before
  end
end

defmodule DispensaWeb.ProfileLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Accounts, Kitchen, Repo}
  alias DispensaWeb.Auth
  alias Ecto.Adapters.SQL.Sandbox

  @endpoint DispensaWeb.Endpoint
  @inputs %{
    "age" => "41",
    "height" => "174",
    "weight" => "78.5",
    "sex" => "male",
    "activity" => "moderate",
    "goal" => "maintain",
    "mode" => "express",
    "pizza" => "yes",
    "gluten" => "yes",
    "stores" => ["KoRo", "Lidl"],
    "eligible" => "yes"
  }

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  defp signup(username) do
    {:ok, _, code} = Accounts.invite(:home)

    member =
      post(build_conn(), "/registrati", %{
        "invite_token" => code,
        "username" => username,
        "password" => "example phrase 123!"
      })

    assert redirected_to(member) == "/"
    assert {:ok, {:user, _} = scope} = Auth.kitchen(Plug.Conn.get_session(member))
    {member, scope}
  end

  defp body(scope), do: Kitchen.load(scope).body

  defp profile(member) do
    {:ok, view, _} = live(recycle(member), "/profilo")
    view
  end

  defp calculate(view) do
    view |> element(".consult-options button[phx-click=edit]") |> render_click()
    view |> form("#profile-form", @inputs) |> render_submit()
    assert has_element?(view, "#profile[data-stage=proposal]")
    assert has_element?(view, "#profile-targets", "Fibre")
  end

  defp accept(view) do
    view |> form("#profile-targets", %{"confirm" => "yes"}) |> render_submit()
    assert_redirect(view, "/")
  end

  test "guests cannot enter a profile and a new member is sent there before generating any meals" do
    assert redirected_to(get(build_conn(), "/profilo")) == "/login"
    {member, scope} = signup("new.member")
    assert redirected_to(get(member, "/")) == "/profilo"
    view = profile(member)
    assert has_element?(view, "form[action='/logout']")
    refute has_element?(view, "#openai")
    refute has_element?(view, "#progress")
    assert body(scope)["weeks"] == %{}
    refute body(scope)["targets"]["set"]
  end

  test "manual targets create the first week without requiring or inventing a personal profile" do
    {member, scope} = signup("manual")
    view = profile(member)
    view |> element("button[phx-click=manual]") |> render_click()
    assert has_element?(view, "#profile-targets[phx-submit=manual-targets]")
    render_submit(view, "manual-targets", %{"kcal" => "2200"})
    refute body(scope)["targets"]["set"]
    assert body(scope)["weeks"] == %{}

    view
    |> form("#profile-targets", %{
      "kcal" => "2200",
      "protein" => "110",
      "fat" => "72",
      "carbs" => "278"
    })
    |> render_submit()

    assert_redirect(view, "/")
    saved = body(scope)
    refute saved["profile"]

    assert %{"set" => true, "kcal" => 2200, "protein" => 110, "pizza" => false, "gluten" => false} =
             saved["targets"]

    assert map_size(saved["weeks"]) == 1
    assert {:ok, _, _} = live(recycle(member), "/")
    assert body(:home)["weeks"] == %{}
  end

  test "eligibility, review and explicit confirmation are required before storing a proposal" do
    {member, scope} = signup("estimate")
    view = profile(member)
    initial = body(scope)
    view |> element(".consult-options button[phx-click=edit]") |> render_click()
    refute has_element?(view, "#profile-form input[name=pizza][checked]")
    render_submit(view, "estimate", Map.delete(@inputs, "eligible"))
    assert has_element?(view, "#profile-form")
    render_submit(view, "estimate", Map.put(@inputs, "age", "16"))
    assert has_element?(view, "#profile-form")
    assert body(scope) == initial

    view |> form("#profile-form", @inputs) |> render_submit()
    assert has_element?(view, "#profile[data-stage=proposal]")
    render_submit(view, "confirm", %{})
    assert body(scope) == initial
    view |> form("#profile-targets", %{"confirm" => "yes", "protein" => "5"}) |> render_submit()
    assert body(scope) == initial
    assert has_element?(view, "#profile-targets")
    accept(view)

    saved = body(scope)

    assert %{"age" => 41, "height" => 174, "weight" => 78.5, "goal" => "maintain"} =
             saved["profile"]

    assert saved["profile"]["estimate"]["kcal"] == saved["targets"]["kcal"]

    assert %{
             "set" => true,
             "pizza" => true,
             "gluten" => true,
             "mode" => "express",
             "fiber" => 25,
             "salt" => 5
           } = saved["targets"]

    assert saved["stores"]["preferred"] == ["KoRo", "Lidl"]
    assert map_size(saved["weeks"]) == 1
    [week] = Map.keys(saved["weeks"])
    assert Kitchen.exceptions(saved, week) == %{}
    assert Kitchen.meal_mode(saved, week, {4, "lunch"}) == "express"
    refute Map.has_key?(saved, "messages")
    assert has_element?(profile(member), ".profile-summary", "Mantenere il peso")
  end

  test "a check-in can seed a fresh proposal and erasing profile data leaves the personal diary intact" do
    {member, scope} = signup("check.in")
    {other, other_scope} = signup("second")
    other_body = body(other_scope)
    view = profile(member)
    calculate(view)
    accept(view)
    {:ok, menu, _} = live(recycle(member), "/")
    render_click(menu, "day", %{"value" => "0"})
    render_click(menu, "done", %{"slot" => "lunch"})
    saved = body(scope)
    [week] = Map.keys(saved["weeks"])
    assert Kitchen.meals(saved, week)["0-lunch"]["done"]

    view = profile(member)

    view
    |> form("#progress-form", %{"weight" => "77,8", "hunger" => "low", "energy" => "high"})
    |> render_submit()

    assert has_element?(view, ".progress-history tbody tr", "77,8")
    checked = body(scope)

    assert [%{"weight" => 77.8, "hunger" => "low", "energy" => "high"}] =
             Map.values(checked["progress"])

    assert Map.delete(checked, "progress") == saved
    assert body(other_scope) == other_body
    refute has_element?(profile(other), "#progress")
    assert body(:home)["weeks"] == %{}

    view |> element("button[phx-click=review-progress]") |> render_click()
    assert has_element?(view, "#profile-form input[name=weight][value='77.8']")
    view |> element("button[phx-click=start]") |> render_click()
    render_submit(view, "erase-profile", %{})
    assert body(scope) == checked
    view |> form("form[phx-submit=erase-profile]", %{"erase" => "yes"}) |> render_submit()
    assert body(scope) == Map.drop(checked, ["profile", "progress"])
    refute has_element?(view, "#progress")
    refute has_element?(view, ".profile-summary")
    assert {:ok, _, _} = live(recycle(member), "/")
    assert body(other_scope) == other_body
  end

  test "the existing owner can choose a profile without regenerating the week or losing logged meals" do
    owner =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, menu, _} = live(recycle(owner), "/")
    render_click(menu, "day", %{"value" => "0"})
    render_click(menu, "done", %{"slot" => "lunch"})
    before = body(:home)
    [week] = Map.keys(before["weeks"])
    lunch = Kitchen.meals(before, week)["0-lunch"]
    assert lunch["done"]

    view = profile(owner)
    assert has_element?(view, "a[href='/']")
    calculate(view)
    assert has_element?(view, "#profile-targets input[name=apply]")
    accept(view)
    initial = body(:home)
    assert initial["weeks"] == before["weeks"]
    assert initial["profile"]["weight"] == 78.5

    view = profile(owner)
    calculate(view)
    view |> form("#profile-targets", %{"confirm" => "yes", "apply" => "yes"}) |> render_submit()
    assert_redirect(view, "/")
    revised = body(:home)
    assert revised["weeks"][week]["seed"] > initial["weeks"][week]["seed"]
    assert Kitchen.meals(revised, week)["0-lunch"] == lunch
  end

  # On a Monday the current week has no past days and only the last assertion bites.
  test "applying a profile leaves the unlogged past days of the current week alone" do
    {member, scope} = signup("past.days")
    view = profile(member)
    calculate(view)
    accept(view)
    doc = Kitchen.load(scope)
    [week] = Map.keys(doc.body["weeks"])

    # Portions no planner would propose make any rewrite visible.
    marked =
      Map.new(Kitchen.meals(doc.body, week), fn {k, m} ->
        {k, Map.put(m, "items", %{"banana" => 1})}
      end)

    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["weeks", week, "meals"], marked))
    view = profile(member)
    calculate(view)
    view |> form("#profile-targets", %{"confirm" => "yes", "apply" => "yes"}) |> render_submit()
    assert_redirect(view, "/")

    today = Date.day_of_week(DispensaWeb.Display.today_in_rome()) - 1
    past = for {k, _} <- marked, String.to_integer(String.first(k)) < today, do: k
    revised = Kitchen.meals(body(scope), week)
    assert Map.take(revised, past) == Map.take(marked, past)
    refute Map.drop(revised, past) == Map.drop(marked, past)
  end

  test "applying new profile defaults keeps the routine and dated choices" do
    {member, scope} = signup("meal.times")
    view = profile(member)
    calculate(view)
    accept(view)
    [week] = Map.keys(body(scope)["weeks"])
    {:ok, menu, _} = live(recycle(member), "/")
    menu |> element(".edit-times") |> render_click()

    menu
    |> form("#pop-times form")
    |> render_submit(%{
      "routine" => %{"4-lunch" => "instant", "5-lunch" => "cook"},
      "times" => %{"4-lunch" => "cook"}
    })

    view = profile(member)
    calculate(view)
    view |> form("#profile-targets", %{"confirm" => "yes", "apply" => "yes"}) |> render_submit()
    assert_redirect(view, "/")
    updated = body(scope)
    assert Kitchen.weekly_modes(updated)[{4, "lunch"}] == "instant"
    assert Kitchen.exceptions(updated, week) == %{{4, "lunch"} => "cook"}
    assert Kitchen.meal_mode(updated, week, {5, "lunch"}) == "cook"
  end

  test "a stale proposal cannot overwrite changes saved on another device" do
    {member, scope} = signup("two-devices")
    view = profile(member)
    calculate(view)
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "apples"], 300))
    view |> form("#profile-targets", %{"confirm" => "yes"}) |> render_submit()
    assert_redirect(view, "/profilo")
    assert body(scope) == other.body
    refute body(scope)["profile"]
  end

  test "rejects fractional ages near 19/64 and allows clearing strict stores on /profilo" do
    {member, scope} = signup("age.strict")
    doc = Kitchen.load(scope)

    {:ok, _} =
      Kitchen.save(
        doc,
        Map.put(doc.body, "stores", %{"preferred" => ["Lidl"], "strict" => true})
      )

    view = profile(member)
    view |> element(".consult-options button[phx-click=edit]") |> render_click()

    for bad_age <- ["18.999", "64.004"] do
      render_submit(view, "estimate", Map.put(@inputs, "age", bad_age))
      assert has_element?(view, "#profile-form")
    end

    render_submit(view, "estimate", Map.delete(@inputs, "stores"))
    assert has_element?(view, "#profile[data-stage=proposal]")
    accept(view)
    saved = body(scope)
    assert saved["stores"] == %{"preferred" => [], "strict" => false}
  end
end

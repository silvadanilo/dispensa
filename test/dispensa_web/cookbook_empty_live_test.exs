defmodule DispensaWeb.CookbookEmptyLiveTest do
  @moduledoc "«Ricette» before anyone has loaded a list of recipes."
  # The list is cached for the whole application: not beside other tests.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Cookbook, Kitchens}
  @endpoint DispensaWeb.Endpoint

  @stored {Cookbook, :stored}

  setup do
    before = Application.get_env(:dispensa, :cookbook)
    file = Path.join(System.tmp_dir!(), "dispensa-empty-#{System.unique_integer([:positive])}")
    File.write!(file, "[]")
    Application.put_env(:dispensa, :cookbook, file)
    :persistent_term.erase(@stored)

    on_exit(fn ->
      File.rm(file)

      if before,
        do: Application.put_env(:dispensa, :cookbook, before),
        else: Application.delete_env(:dispensa, :cookbook)

      :persistent_term.erase(@stored)
    end)

    c = Kitchens.isolated_live()
    Kitchens.ready(c.scope, &Kitchens.with_menu/1)
    c
  end

  test "the ideas of Dispensa are there, without a search over nothing", %{conn: conn} do
    {:ok, view, _} = live(conn, "/ricette")
    assert Cookbook.all() == []
    assert has_element?(view, "h1", "Ricette")
    assert has_element?(view, "nav.menu a", "Cosa posso cucinare adesso")
    assert render(view) =~ "quando c’è un elenco caricato"
    refute has_element?(view, "#cerca-ricetta")
    refute has_element?(view, "[role=group]")
    refute render(view) =~ "non trovo ricette vicine"
  end
end

defmodule DispensaWeb.ErrorHTML do
  def render("403.html", _assigns), do: "Richiesta scaduta. Ricarica la pagina e riprova."
  def render("404.html", _assigns), do: "Pagina non trovata."
  def render(_template, _assigns), do: "Si è verificato un errore. Riprova tra poco."
end

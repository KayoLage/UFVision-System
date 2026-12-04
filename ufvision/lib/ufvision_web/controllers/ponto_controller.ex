defmodule UfvisionWeb.PontoController do
  @moduledoc """
  Bater ponto. Rota protegida (ver o scope com `:authenticate_user` no router).

  FASE 4: aqui entram `index` com dados reais, `clock_in` e `clock_out`.
  """
  use UfvisionWeb, :controller

  def index(conn, _params) do
    render(conn, :index, page_title: "Bater ponto")
  end
end

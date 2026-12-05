defmodule UfvisionWeb.PontoController do
  @moduledoc """
  Bater ponto. Rotas protegidas (scope com `:authenticate_user` no router).

  Todas as ações usam `conn.assigns.current_user`: o usuário NUNCA vem de
  parâmetro da requisição, então ninguém consegue bater ponto por outra pessoa.
  """
  use UfvisionWeb, :controller

  alias Ufvision.Attendance

  def index(conn, params) do
    user = conn.assigns.current_user
    now = DateTime.utc_now()

    render(conn, :index,
      page_title: "Bater ponto",
      open_entry: Attendance.get_open_entry(user),
      history:
        Attendance.paginate_entries(user, UfvisionWeb.Pagination.parse_page(params["pagina"])),
      summary: Attendance.summary(user, now),
      now: now
    )
  end

  def clock_in(conn, _params) do
    case Attendance.clock_in(conn.assigns.current_user) do
      {:ok, _entry} ->
        conn |> put_flash(:info, "Entrada registrada.") |> redirect(to: ~p"/ponto")

      {:error, :already_clocked_in} ->
        conn
        |> put_flash(:error, "Você já tem uma entrada em aberto.")
        |> redirect(to: ~p"/ponto")

      {:error, _changeset} ->
        conn
        |> put_flash(:error, "Não foi possível registrar a entrada.")
        |> redirect(to: ~p"/ponto")
    end
  end

  def clock_out(conn, _params) do
    case Attendance.clock_out(conn.assigns.current_user) do
      {:ok, _entry} ->
        conn |> put_flash(:info, "Saída registrada.") |> redirect(to: ~p"/ponto")

      {:error, :not_clocked_in} ->
        conn
        |> put_flash(:error, "Você não tem uma entrada em aberto.")
        |> redirect(to: ~p"/ponto")

      {:error, _changeset} ->
        conn
        |> put_flash(:error, "Não foi possível registrar a saída.")
        |> redirect(to: ~p"/ponto")
    end
  end
end

defmodule UfvisionWeb.FaltasController do
  @moduledoc """
  Justificativa de faltas. Rotas protegidas.

  O autor da justificativa é SEMPRE o usuário logado; e quais justificativas
  aparecem na lista é decidido pelo contexto (`Absences.list_justifications/1`).
  """
  use UfvisionWeb, :controller

  alias Ufvision.{Absences, Accounts, Clock, Meetings}
  alias UfvisionWeb.DateTimeField

  def index(conn, _params) do
    render_index(conn, Absences.change_justification())
  end

  def create(conn, %{"justification" => params}) when is_map(params) do
    params = DateTimeField.parse_dates(params, ["meeting_date"])

    case Absences.create_justification(conn.assigns.current_user, params) do
      {:ok, _justification} ->
        conn
        |> put_flash(:info, "Justificativa enviada.")
        |> redirect(to: ~p"/faltas")

      {:error, %Ecto.Changeset{} = changeset} ->
        # Reexibe o formulário com o que a pessoa digitou e as mensagens de erro.
        render_index(conn, changeset)

      {:error, :forbidden} ->
        conn
        |> put_flash(:error, "Você não tem permissão para esta ação.")
        |> redirect(to: ~p"/faltas")
    end
  end

  # Formulário adulterado / sem parâmetros.
  def create(conn, _params) do
    conn
    |> put_flash(:error, "Preencha o formulário para enviar a justificativa.")
    |> redirect(to: ~p"/faltas")
  end

  defp render_index(conn, changeset) do
    user = conn.assigns.current_user

    render(conn, :index,
      page_title: "Justificativa de faltas",
      changeset: changeset,
      justifications: Absences.list_justifications(user),
      meetings: Meetings.list_justifiable(user),
      can_view_all: Accounts.can_view_all?(user),
      sectors: Accounts.sectors_by_name(),
      # limite do campo de data: hoje, no horário de Brasília
      today: Date.to_iso8601(Clock.today())
    )
  end
end

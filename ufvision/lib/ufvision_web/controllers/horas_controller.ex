defmodule UfvisionWeb.HorasController do
  @moduledoc """
  Horas de sede. Rota protegida. O filtro vem em `?periodo=semana|mes|tudo`.

  Quem pode ver quais membros NÃO é decidido aqui: o contexto
  (`Attendance.hours_report/3`) já devolve só o que o usuário logado pode ver.
  """
  use UfvisionWeb, :controller

  alias Ufvision.{Accounts, Attendance}

  def index(conn, params) do
    user = conn.assigns.current_user

    render(conn, :index,
      page_title: "Horas de sede",
      period: parse_period(params["periodo"]),
      rows: Attendance.hours_report(user, parse_period(params["periodo"])),
      sectors: Accounts.sectors_by_name(),
      restricted: not Accounts.can_view_all?(user)
    )
  end

  # Lista fechada: nunca convertemos texto da URL em átomo (String.to_atom).
  # Valor desconhecido, ausente ou malformado cai em :week.
  defp parse_period("mes"), do: :month
  defp parse_period("tudo"), do: :all
  defp parse_period(_other), do: :week
end

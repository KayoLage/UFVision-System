defmodule Ufvision.Attendance do
  @moduledoc """
  Contexto do ponto: registrar entrada/saída da sede e somar horas.

  Regras (herdadas do `ponto.js` do front-end, agora garantidas no servidor):

    * Cada membro tem no máximo UM registro aberto (sem saída). Quem garante
      isso é um índice único parcial no banco, então vale até com cliques
      simultâneos.
    * "Hoje", "semana" (começa no domingo) e "mês" usam o horário de Brasília.
    * Uma visita entra no total do período em que a ENTRADA aconteceu. Visitas
      em andamento contam o tempo até agora.
    * Todas as funções recebem o usuário como argumento: nunca há como mexer
      no ponto de outra pessoa.
    * O relatório de horas (`hours_report/3`) aplica a regra de visibilidade:
      só capitão e chefes de setor veem a equipe toda; os demais veem só a si.
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Clock, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Attendance.TimeEntry

  # ----------------------------------------------------------------- Consultas

  @doc "Registro aberto (sem saída) do usuário, ou `nil`."
  def get_open_entry(%User{id: user_id}) do
    Repo.one(from e in TimeEntry, where: e.user_id == ^user_id and is_nil(e.clock_out_at))
  end

  @doc "Todos os registros do usuário, do mais recente para o mais antigo."
  def list_entries(%User{id: user_id}) do
    Repo.all(
      from e in TimeEntry,
        where: e.user_id == ^user_id,
        order_by: [desc: e.clock_in_at, desc: e.id]
    )
  end

  # ------------------------------------------------------------------- Comandos

  @doc """
  Registra a entrada. `now` existe para permitir testes com horário fixo.

  Retorna `{:ok, entry}` ou `{:error, :already_clocked_in}` se já houver
  uma entrada em aberto.
  """
  def clock_in(%User{} = user, now \\ DateTime.utc_now()) do
    attrs = %{user_id: user.id, clock_in_at: DateTime.truncate(now, :second)}

    %TimeEntry{}
    |> TimeEntry.clock_in_changeset(attrs)
    |> Repo.insert()
    |> case do
      {:ok, entry} ->
        {:ok, entry}

      {:error, %Ecto.Changeset{} = changeset} ->
        if open_entry_conflict?(changeset),
          do: {:error, :already_clocked_in},
          else: {:error, changeset}
    end
  end

  @doc """
  Registra a saída do registro aberto.

  Retorna `{:ok, entry}`, `{:error, :not_clocked_in}` (não há entrada aberta)
  ou `{:error, changeset}`.
  """
  def clock_out(%User{} = user, now \\ DateTime.utc_now()) do
    case get_open_entry(user) do
      nil ->
        {:error, :not_clocked_in}

      %TimeEntry{} = entry ->
        entry
        |> TimeEntry.clock_out_changeset(%{clock_out_at: DateTime.truncate(now, :second)})
        |> Repo.update()
    end
  end

  # -------------------------------------------------------------------- Duração

  @doc "Duração em segundos. Registro aberto conta até `now`."
  def duration_seconds(%TimeEntry{} = entry, now \\ DateTime.utc_now()) do
    finished_at = entry.clock_out_at || now
    max(DateTime.diff(finished_at, entry.clock_in_at), 0)
  end

  @doc "Duração em horas decimais (ex.: 1.5 = 1h30)."
  def duration_hours(%TimeEntry{} = entry, now \\ DateTime.utc_now()) do
    duration_seconds(entry, now) / 3600
  end

  # --------------------------------------------------------------------- Resumo

  @doc """
  Totais em horas decimais: `%{today: _, week: _, month: _}`.
  """
  def summary(%User{id: user_id}, now \\ DateTime.utc_now()) do
    today_start = Clock.beginning_of_day(now)
    week_start = Clock.beginning_of_week(now)
    month_start = Clock.beginning_of_month(now)

    # A semana pode ter começado no mês anterior: buscamos desde o mais antigo.
    earliest = Enum.min([week_start, month_start], DateTime)
    entries = list_entries_since(user_id, earliest)

    %{
      today: total_hours(entries, today_start, now),
      week: total_hours(entries, week_start, now),
      month: total_hours(entries, month_start, now)
    }
  end

  defp list_entries_since(user_id, %DateTime{} = since) do
    Repo.all(from e in TimeEntry, where: e.user_id == ^user_id and e.clock_in_at >= ^since)
  end

  defp total_hours(entries, since, now) do
    entries
    |> Enum.filter(fn entry -> DateTime.compare(entry.clock_in_at, since) != :lt end)
    |> Enum.map(&duration_seconds(&1, now))
    |> Enum.sum()
    |> Kernel./(3600)
  end

  # ------------------------------------------------------------ Relatório (Fase 5)

  @doc """
  Relatório de horas por membro, do que mais contribuiu para o que menos.

  `period` é `:week` (desde o domingo), `:month` ou `:all`. Retorna uma lista de
  `%{user: user, visits: n, hours: horas_decimais, on_site: boolean}`.

  REGRA DE PERMISSÃO (fica aqui, não no controller): se `viewer` não puder ver
  todos (`Accounts.can_view_all?/1`), a lista traz apenas ele mesmo, não importa
  o que venha na URL.

  `on_site` indica se o membro está na sede AGORA (registro aberto), mesmo que
  a entrada tenha sido antes do período filtrado.
  """
  def hours_report(%User{} = viewer, period, now \\ DateTime.utc_now())
      when period in [:week, :month, :all] do
    users = visible_users(viewer)
    user_ids = Enum.map(users, & &1.id)

    entries_by_user =
      user_ids
      |> entries_for_users(period_start(period, now))
      |> Enum.group_by(& &1.user_id)

    on_site = open_user_ids(user_ids)

    users
    |> Enum.map(fn user ->
      entries = Map.get(entries_by_user, user.id, [])

      %{
        user: user,
        visits: length(entries),
        hours: entries |> Enum.map(&duration_seconds(&1, now)) |> Enum.sum() |> Kernel./(3600),
        on_site: MapSet.member?(on_site, user.id)
      }
    end)
    |> Enum.sort_by(&{-&1.hours, &1.user.name})
  end

  defp visible_users(%User{} = viewer) do
    if Accounts.can_view_all?(viewer), do: Accounts.list_users(), else: [viewer]
  end

  defp period_start(:week, now), do: Clock.beginning_of_week(now)
  defp period_start(:month, now), do: Clock.beginning_of_month(now)
  defp period_start(:all, _now), do: nil

  defp entries_for_users(user_ids, since) do
    query = from e in TimeEntry, where: e.user_id in ^user_ids

    query =
      if since, do: from(e in query, where: e.clock_in_at >= ^since), else: query

    Repo.all(query)
  end

  defp open_user_ids(user_ids) do
    Repo.all(
      from e in TimeEntry,
        where: e.user_id in ^user_ids and is_nil(e.clock_out_at),
        select: e.user_id
    )
    |> MapSet.new()
  end

  # O índice único parcial do banco devolve erro no campo :user_id.
  defp open_entry_conflict?(%Ecto.Changeset{errors: errors}) do
    Enum.any?(errors, fn
      {:user_id, {_message, opts}} -> opts[:constraint] == :unique
      _other -> false
    end)
  end
end

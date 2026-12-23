defmodule Ufvision.Performance do
  @moduledoc """
  Entregas por semana: tarefas concluídas e horas na sede, de uma pessoa ou da
  equipe toda.

    * Todos veem o total da equipe e o próprio; o de outra pessoa, só os capitães
      (mesma regra das horas, `Accounts.can_view_all?/1`).
    * A tarefa conta na semana em que foi concluída, para quem era o responsável.
      Sem responsável, conta só para a equipe e o setor.
    * A visita à sede conta na semana da entrada. A semana começa no domingo.
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Attendance, Clock, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Tasks.Task

  @doc """
  `scope` é `:team` ou o id de uma pessoa. Retorna `{:error, :forbidden}` ou
  `{:ok, report}`, com `weeks` (da mais antiga para a atual), os totais `tasks` e
  `hours`, `with_deadline`/`on_time` (tarefas com prazo e as entregues dentro dele)
  e `sectors`, só para a equipe. As horas por setor vêm `nil` para quem não vê as
  horas dos outros: num setor de uma pessoa só, seriam as dela.
  """
  def report(%User{} = viewer, scope, weeks, now \\ DateTime.utc_now()) do
    if scope in [:team, viewer.id] or Accounts.can_view_all?(viewer) do
      Attendance.close_stale_entries(now)
      this_week = now |> Clock.today() |> Date.beginning_of_week(:sunday)
      starts = for i <- (weeks - 1)..0//-1, do: Date.add(this_week, -7 * i)
      since = now |> Clock.beginning_of_week() |> DateTime.add(-7 * (weeks - 1), :day)

      {:ok, build(tasks(scope, since), entries(scope, since, now), starts, scope, viewer)}
    else
      {:error, :forbidden}
    end
  end

  defp build(tasks, entries, starts, scope, viewer) do
    tasks_by_week = Enum.frequencies_by(tasks, &week_of(&1.completed_at))
    hours_by_week = sum_hours(entries, & &1.week)
    with_deadline = Enum.filter(tasks, & &1.due_on)

    %{
      weeks:
        for(
          start <- starts,
          do: %{
            start: start,
            tasks: Map.get(tasks_by_week, start, 0),
            hours: Map.get(hours_by_week, start, 0.0)
          }
        ),
      tasks: length(tasks),
      hours: entries |> Enum.map(& &1.hours) |> Enum.sum(),
      with_deadline: length(with_deadline),
      on_time:
        Enum.count(with_deadline, &(not Date.after?(Clock.today(&1.completed_at), &1.due_on))),
      sectors: if(scope == :team, do: sectors(tasks, entries, viewer), else: [])
    }
  end

  defp sectors(tasks, entries, viewer) do
    tasks_by_sector = Enum.frequencies_by(tasks, & &1.sector)
    hours_by_sector = sum_hours(entries, & &1.sector)

    for %{name: name} <- Accounts.list_sectors() do
      %{
        name: name,
        tasks: Map.get(tasks_by_sector, name, 0),
        hours: if(Accounts.can_view_all?(viewer), do: Map.get(hours_by_sector, name, 0.0))
      }
    end
  end

  defp tasks(scope, since) do
    query = from t in Task, where: t.status == :done and t.completed_at >= ^since
    Repo.all(if scope == :team, do: query, else: where(query, assignee_id: ^scope))
  end

  defp entries(scope, since, now) do
    query =
      from e in TimeEntry,
        join: u in assoc(e, :user),
        where: e.clock_in_at >= ^since,
        select: {e, u.sector}

    query = if scope == :team, do: query, else: where(query, user_id: ^scope)

    for {entry, sector} <- Repo.all(query) do
      hours = Attendance.duration_hours(entry, now)
      %{week: week_of(entry.clock_in_at), sector: sector, hours: hours}
    end
  end

  defp sum_hours(entries, key),
    do:
      Enum.reduce(entries, %{}, fn e, acc ->
        Map.update(acc, key.(e), e.hours, &(&1 + e.hours))
      end)

  defp week_of(datetime), do: datetime |> Clock.today() |> Date.beginning_of_week(:sunday)
end

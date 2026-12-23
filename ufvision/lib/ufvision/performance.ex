defmodule Ufvision.Performance do
  @moduledoc """
  Entregas ao longo do tempo: tarefas concluídas e horas na sede, de uma pessoa ou da
  equipe toda.

    * Todos veem o total da equipe e o próprio; o de outra pessoa, só os capitães
      (mesma regra das horas, `Accounts.can_view_all?/1`).
    * A tarefa conta no dia em que foi concluída, para quem é o responsável.
      Sem responsável, conta só para a equipe e o setor.
    * A visita à sede conta no dia da entrada. Os dias são os de Brasília, e a semana
      começa no domingo.
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Attendance, Clock, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Tasks.Task

  @periods [:week, :month, :semester, :year, :all]

  # No período "tudo", acima disto os meses viram anos, para o gráfico caber.
  @max_months 36

  def periods, do: @periods

  @doc """
  `scope` é `:team` ou o id de uma pessoa. `period`:

    * `:week` e `:month`: a semana e o mês atuais, por dia;
    * `:semester`: as últimas 26 semanas, por semana;
    * `:year`: os últimos 12 meses, por mês;
    * `:all`: desde a primeira entrega, por mês (ou por ano, se for muito tempo).

  Retorna `{:error, :forbidden}` ou `{:ok, report}`, com `unit` (`:day`, `:week`,
  `:month` ou `:year`), `buckets` (`%{start: _, finish: _, tasks: _, hours: _}`, do
  mais antigo para o atual), os totais `tasks` e `hours`, `with_deadline`/`on_time`
  (tarefas com prazo e as entregues dentro dele) e `sectors`, só para a equipe. As
  horas por setor vêm `nil` para quem não vê as horas dos outros: num setor de uma
  pessoa só, seriam as dela.
  """
  def report(%User{} = viewer, scope, period, now \\ DateTime.utc_now())
      when period in @periods do
    if scope in [:team, viewer.id] or Accounts.can_view_all?(viewer) do
      Attendance.close_stale_entries(now)
      today = Clock.today(now)
      {unit, from, to} = range(period, today, scope)
      since = Clock.local_to_utc(NaiveDateTime.new!(from, ~T[00:00:00]))
      tasks = tasks(scope, since)
      entries = entries(scope, since, now)

      {:ok,
       Map.merge(totals(tasks, entries), %{
         unit: unit,
         buckets: buckets(tasks, entries, unit, from, to),
         sectors: if(scope == :team, do: sectors(tasks, entries, viewer), else: [])
       })}
    else
      {:error, :forbidden}
    end
  end

  # ------------------------------------------------------------------- Período

  defp range(:week, today, _scope) do
    from = bucket_start(today, :week)
    {:day, from, Date.add(from, 6)}
  end

  defp range(:month, today, _scope),
    do: {:day, bucket_start(today, :month), Date.end_of_month(today)}

  defp range(:semester, today, _scope),
    do: {:week, Date.add(bucket_start(today, :week), -25 * 7), today}

  defp range(:year, today, _scope),
    do: {:month, today |> bucket_start(:month) |> Date.shift(month: -11), today}

  defp range(:all, today, scope) do
    first = first_day(scope) || today
    months = (today.year - first.year) * 12 + today.month - first.month + 1
    unit = if months > @max_months, do: :year, else: :month
    {unit, bucket_start(first, unit), today}
  end

  defp first_day(scope) do
    [
      Repo.aggregate(done_tasks(scope), :min, :completed_at),
      Repo.aggregate(visits(scope), :min, :clock_in_at)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&Clock.today/1)
    |> Enum.min(Date, fn -> nil end)
  end

  defp bucket_start(date, :day), do: date
  defp bucket_start(date, :week), do: Date.beginning_of_week(date, :sunday)
  defp bucket_start(date, :month), do: Date.beginning_of_month(date)
  defp bucket_start(date, :year), do: %{date | month: 1, day: 1}

  defp buckets(tasks, entries, unit, from, to) do
    tasks_by_bucket = Enum.frequencies_by(tasks, &bucket_start(&1.day, unit))
    hours_by_bucket = sum_hours(entries, &bucket_start(&1.day, unit))

    from
    |> Stream.iterate(&Date.shift(&1, [{unit, 1}]))
    |> Enum.take_while(&(not Date.after?(&1, to)))
    |> Enum.map(fn start ->
      %{
        start: start,
        finish: start |> Date.shift([{unit, 1}]) |> Date.add(-1),
        tasks: Map.get(tasks_by_bucket, start, 0),
        hours: Map.get(hours_by_bucket, start, 0.0)
      }
    end)
  end

  # -------------------------------------------------------------------- Totais

  defp totals(tasks, entries) do
    with_deadline = Enum.filter(tasks, & &1.due_on)

    %{
      tasks: length(tasks),
      hours: entries |> Enum.map(& &1.hours) |> Enum.sum(),
      with_deadline: length(with_deadline),
      on_time: Enum.count(with_deadline, &(not Date.after?(&1.day, &1.due_on)))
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

  # -------------------------------------------------------------------- Consulta

  defp done_tasks(:team), do: from(t in Task, where: t.status == :done)
  defp done_tasks(user_id), do: where(done_tasks(:team), assignee_id: ^user_id)

  defp visits(:team), do: TimeEntry
  defp visits(user_id), do: where(TimeEntry, user_id: ^user_id)

  defp tasks(scope, since) do
    for task <- Repo.all(from t in done_tasks(scope), where: t.completed_at >= ^since),
        do: %{day: Clock.today(task.completed_at), due_on: task.due_on, sector: task.sector}
  end

  defp entries(scope, since, now) do
    query =
      from e in visits(scope),
        join: u in assoc(e, :user),
        where: e.clock_in_at >= ^since,
        select: {e, u.sector}

    for {entry, sector} <- Repo.all(query) do
      hours = Attendance.duration_hours(entry, now)
      %{day: Clock.today(entry.clock_in_at), sector: sector, hours: hours}
    end
  end

  defp sum_hours(entries, key) do
    Enum.reduce(entries, %{}, fn e, acc -> Map.update(acc, key.(e), e.hours, &(&1 + e.hours)) end)
  end
end

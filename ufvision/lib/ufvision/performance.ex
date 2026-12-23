defmodule Ufvision.Performance do
  @moduledoc """
  Entregas ao longo do tempo: tarefas concluídas e horas na sede, de uma pessoa ou da
  equipe toda.

    * Todos veem o total da equipe e o próprio. O de outra pessoa, só o capitão geral e
      os orientadores (qualquer uma) e o capitão de setor (os membros do setor que comanda). É mais
      restrito que a tela de horas, que segue `Accounts.can_view_all?/1`.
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
  Pessoas que `viewer` pode ver uma a uma, incluindo ele, em ordem alfabética. Os
  orientadores não têm entregas: nunca estão na lista.
  """
  def list_people(%User{} = viewer),
    do: Enum.filter(Accounts.list_participants(), &can_view?(viewer, &1))

  # Quem gerencia a pessoa também vê as entregas dela: a regra de setor é a mesma.
  defp can_view?(%User{id: id}, %User{id: id}), do: true
  defp can_view?(%User{role: :advisor}, _person), do: true
  defp can_view?(viewer, person), do: Accounts.can_manage_user?(viewer, person)

  @doc """
  `scope` é `:team` ou o id de uma pessoa. `period`:

    * `:week` e `:month`: a semana e o mês atuais, por dia;
    * `:semester`: as últimas 26 semanas, por semana;
    * `:year`: os últimos 12 meses, por mês;
    * `:all`: desde a primeira entrega, por mês (ou por ano, se for muito tempo).

  Retorna `{:error, :forbidden}` ou `{:ok, report}`, com `unit` (`:day`, `:week`,
  `:month` ou `:year`), `buckets` (`%{start: _, finish: _, tasks: _, hours: _}`, do
  mais antigo para o atual), os totais `tasks` e `hours`, `with_deadline`/`on_time`
  (tarefas com prazo e as entregues dentro dele), `sectors`, só para a equipe, e
  `profile`, só para uma pessoa (`nil` na equipe).

  As horas por setor vêm `nil` para quem não vê todas as pessoas (o capitão geral e os
  orientadores veem): a Capitania só tem o capitão geral, e as horas do setor seriam as dele.

  `profile` compara a pessoa com a média da equipe no mesmo período, em pares
  `{pessoa, média}`: `tasks`, `hours`, `days` (dias diferentes em que foi à sede) e
  `on_time` (% das tarefas com prazo entregues nele; `nil` se a pessoa não entregou
  nenhuma com prazo). A média divide por todos da equipe, até quem não entregou nada.
  Quem saiu dela ou virou orientador conta nos totais, mas não na média.
  """
  def report(%User{} = viewer, scope, period, now \\ DateTime.utc_now())
      when period in @periods do
    if scope == :team or Enum.any?(list_people(viewer), &(&1.id == scope)) do
      Attendance.close_stale_entries(now)
      today = Clock.today(now)
      {unit, from, to} = range(period, today, scope)
      since = Clock.local_to_utc(NaiveDateTime.new!(from, ~T[00:00:00]))
      team_tasks = tasks(since)
      team_entries = entries(since, now)
      tasks = only(team_tasks, scope)
      entries = only(team_entries, scope)

      {:ok,
       Map.merge(totals(tasks, entries), %{
         unit: unit,
         buckets: buckets(tasks, entries, unit, from, to),
         sectors: if(scope == :team, do: sectors(tasks, entries, viewer), else: []),
         profile: if(scope != :team, do: profile(tasks, entries, team_tasks, team_entries))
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
        hours: if(viewer.role in [:captain, :advisor], do: Map.get(hours_by_sector, name, 0.0))
      }
    end
  end

  # ----------------------------------------------------- Pessoa x média da equipe

  defp profile(tasks, entries, team_tasks, team_entries) do
    own = totals(tasks, entries)
    participants = Accounts.list_participants()
    everyone = Accounts.list_users() ++ Accounts.list_former_users()
    others = Enum.map(everyone -- participants, & &1.id)
    [team_tasks, team_entries] = for r <- [team_tasks, team_entries], do: without(r, others)
    team = totals(team_tasks, team_entries)
    people = length(participants)

    %{
      tasks: {own.tasks, team.tasks / people},
      on_time: if(own.with_deadline > 0, do: {on_time_percent(own), on_time_percent(team)}),
      hours: {own.hours, team.hours / people},
      days: {count_days(entries), count_days(team_entries) / people}
    }
  end

  defp on_time_percent(totals), do: totals.on_time * 100 / totals.with_deadline

  # Sair e voltar no mesmo dia conta uma vez só, por pessoa.
  defp count_days(entries), do: entries |> Enum.uniq_by(&{&1.user_id, &1.day}) |> length()

  # -------------------------------------------------------------------- Consulta

  defp done_tasks(:team), do: from(t in Task, where: t.status == :done)
  defp done_tasks(user_id), do: where(done_tasks(:team), assignee_id: ^user_id)

  defp visits(:team), do: TimeEntry
  defp visits(user_id), do: where(TimeEntry, user_id: ^user_id)

  # A equipe toda de uma vez: a pessoa sai do mesmo resultado, em `only/2`.
  defp tasks(since) do
    for task <- Repo.all(from t in done_tasks(:team), where: t.completed_at >= ^since) do
      %{
        user_id: task.assignee_id,
        day: Clock.today(task.completed_at),
        due_on: task.due_on,
        sector: task.sector
      }
    end
  end

  defp entries(since, now) do
    query =
      from e in visits(:team),
        join: u in assoc(e, :user),
        where: e.clock_in_at >= ^since,
        select: {e, u.sector}

    for {entry, sector} <- Repo.all(query) do
      %{
        user_id: entry.user_id,
        day: Clock.today(entry.clock_in_at),
        sector: sector,
        hours: Attendance.duration_hours(entry, now)
      }
    end
  end

  defp only(rows, :team), do: rows
  defp only(rows, user_id), do: Enum.filter(rows, &(&1.user_id == user_id))

  defp without(rows, user_ids), do: Enum.reject(rows, &(&1.user_id in user_ids))

  defp sum_hours(entries, key) do
    Enum.reduce(entries, %{}, fn e, acc -> Map.update(acc, key.(e), e.hours, &(&1 + e.hours)) end)
  end
end

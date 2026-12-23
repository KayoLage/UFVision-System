defmodule Ufvision.PerformanceTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Accounts, Performance, Tasks}
  alias Ufvision.Attendance.TimeEntry

  # quarta-feira, 16/12/2026, 15h em Brasília
  @now ~U[2026-12-16 18:00:00Z]

  defp delivered(user, completed_at, due_on \\ nil) do
    Repo.insert!(%Tasks.Task{
      title: "Tarefa",
      sector: user.sector,
      assignee_id: user.id,
      status: :done,
      position: 0,
      due_on: due_on,
      completed_at: completed_at
    })
  end

  defp visit(user, clock_in_at, hours) do
    out = DateTime.add(clock_in_at, hours, :hour)
    Repo.insert!(%TimeEntry{user_id: user.id, clock_in_at: clock_in_at, clock_out_at: out})
  end

  setup do
    %{
      captain: user_fixture(%{name: "Ana", role: :captain, sector: "Capitania"}),
      head: user_fixture(%{name: "Davi", role: :sector_head, sector: "Software"}),
      other_head: user_fixture(%{name: "Bia", role: :sector_head, sector: "Mecânica"}),
      member: user_fixture(%{name: "Caio", role: :member, sector: "Software"}),
      other: user_fixture(%{name: "Eva", role: :member, sector: "Mecânica"})
    }
  end

  defp report(user, period), do: elem(Performance.report(user, user.id, period, @now), 1)

  test "a semana vai de domingo a sábado, em dias de Brasília", ctx do
    # sábado 23h30 em Brasília, já domingo em UTC: ainda é a semana anterior
    delivered(ctx.member, ~U[2026-12-13 02:30:00Z])
    delivered(ctx.member, ~U[2026-12-13 03:30:00Z])
    visit(ctx.member, ~U[2026-12-15 12:00:00Z], 2)

    report = report(ctx.member, :week)
    assert report.unit == :day and report.tasks == 1 and report.hours == 2.0
    assert Enum.map(report.buckets, & &1.tasks) == [1, 0, 0, 0, 0, 0, 0]
    assert Enum.map(report.buckets, & &1.hours) == [0.0, 0.0, 2.0, 0.0, 0.0, 0.0, 0.0]
    assert hd(report.buckets).start == ~D[2026-12-13]
  end

  test "mês por dia, semestre por semana e ano por mês, sem o que é anterior", ctx do
    for day <- ~w(2025-12-31 2026-01-01 2026-06-21 2026-11-30 2026-12-01),
        do: delivered(ctx.member, DateTime.new!(Date.from_iso8601!(day), ~T[15:00:00]))

    month = report(ctx.member, :month)
    assert {month.unit, length(month.buckets), month.tasks} == {:day, 31, 1}

    semester = report(ctx.member, :semester)
    assert {semester.unit, length(semester.buckets), semester.tasks} == {:week, 26, 3}
    assert %{start: ~D[2026-06-21], finish: ~D[2026-06-27], tasks: 1} = hd(semester.buckets)

    year = report(ctx.member, :year)
    assert {year.unit, length(year.buckets), year.tasks} == {:month, 12, 4}
    assert %{start: ~D[2026-12-01], finish: ~D[2026-12-31]} = List.last(year.buckets)
  end

  test "tudo começa na primeira entrega, e vira por ano quando é muito tempo", ctx do
    assert [%{start: ~D[2026-12-01], tasks: 0}] = report(ctx.member, :all).buckets

    visit(ctx.member, ~U[2026-09-10 12:00:00Z], 1)

    assert %{unit: :month, buckets: [%{start: ~D[2026-09-01]}, _, _, _]} =
             report(ctx.member, :all)

    delivered(ctx.member, ~U[2022-05-01 12:00:00Z])
    assert %{unit: :year, tasks: 1, buckets: buckets} = report(ctx.member, :all)
    assert Enum.map(buckets, & &1.start.year) == [2022, 2023, 2024, 2025, 2026]
  end

  test "no prazo: o próprio dia do prazo ainda conta", ctx do
    delivered(ctx.member, ~U[2026-12-15 23:00:00Z], ~D[2026-12-15])
    delivered(ctx.member, ~U[2026-12-16 12:00:00Z], ~D[2026-12-15])
    delivered(ctx.member, ~U[2026-12-16 12:00:00Z])

    {:ok, report} = Performance.report(ctx.member, ctx.member.id, :week, @now)
    assert {report.on_time, report.with_deadline, report.tasks} == {1, 2, 3}
  end

  test "o capitão geral vê qualquer pessoa", ctx do
    delivered(ctx.other, @now)
    visit(ctx.other, ~U[2026-12-15 12:00:00Z], 4)

    assert {:ok, %{tasks: 1, hours: 4.0}} =
             Performance.report(ctx.captain, ctx.other.id, :week, @now)

    for person <- [ctx.captain, ctx.head, ctx.other_head, ctx.member],
        do: assert({:ok, _} = Performance.report(ctx.captain, person.id, :week, @now))
  end

  test "o capitão de setor vê os membros do seu setor e a si mesmo, e mais ninguém", ctx do
    delivered(ctx.member, @now)

    assert {:ok, %{tasks: 1}} = Performance.report(ctx.head, ctx.member.id, :week, @now)
    assert {:ok, %{tasks: 0}} = Performance.report(ctx.head, ctx.head.id, :week, @now)

    for person <- [ctx.other, ctx.captain, ctx.other_head],
        do: assert({:error, :forbidden} = Performance.report(ctx.head, person.id, :week, @now))
  end

  test "o membro só vê a si mesmo", ctx do
    colleague = user_fixture(%{role: :member, sector: "Software"})
    assert {:ok, _} = Performance.report(ctx.member, ctx.member.id, :week, @now)

    for person <- [colleague, ctx.other, ctx.head, ctx.captain],
        do: assert({:error, :forbidden} = Performance.report(ctx.member, person.id, :week, @now))
  end

  test "pessoa que não existe dá a mesma resposta de pessoa proibida", ctx do
    for viewer <- [ctx.captain, ctx.head, ctx.member],
        do: assert({:error, :forbidden} = Performance.report(viewer, 0, :week, @now))
  end

  test "list_people traz quem cada cargo pode abrir, em ordem alfabética", ctx do
    names = fn viewer -> Enum.map(Performance.list_people(viewer), & &1.name) end

    assert names.(ctx.captain) == ~w(Ana Bia Caio Davi Eva)
    assert names.(ctx.head) == ~w(Caio Davi)
    assert names.(ctx.member) == ~w(Caio)
  end

  test "todos veem o total da equipe; as horas por setor, só o capitão geral", ctx do
    delivered(ctx.member, @now)
    delivered(ctx.other, @now)
    visit(ctx.other, ~U[2026-12-15 12:00:00Z], 4)

    for viewer <- [ctx.head, ctx.member] do
      {:ok, team} = Performance.report(viewer, :team, :week, @now)
      assert team.tasks == 2 and team.hours == 4.0
      assert %{tasks: 1} = Enum.find(team.sectors, &(&1.name == "Mecânica"))
      assert Enum.all?(team.sectors, &(&1.hours == nil))
    end

    {:ok, team} = Performance.report(ctx.captain, :team, :week, @now)
    assert %{tasks: 1, hours: 4.0} = Enum.find(team.sectors, &(&1.name == "Mecânica"))
    assert Enum.find(team.sectors, &(&1.name == "Capitania")).hours == 0.0
  end

  test "o perfil compara a pessoa com a média de toda a equipe, no mesmo período", ctx do
    delivered(ctx.member, @now, ~D[2026-12-16])
    delivered(ctx.member, @now, ~D[2026-12-15])
    delivered(ctx.member, @now)
    delivered(ctx.other, @now, ~D[2026-12-20])
    delivered(ctx.other, @now, ~D[2026-12-20])
    # fora da semana: não entra nem na pessoa nem na média
    delivered(ctx.member, ~U[2026-12-01 12:00:00Z], ~D[2026-12-01])
    delivered(ctx.other, ~U[2026-12-01 12:00:00Z], ~D[2026-12-01])
    visit(ctx.member, ~U[2026-12-01 12:00:00Z], 8)

    visit(ctx.member, ~U[2026-12-14 12:00:00Z], 2)
    visit(ctx.other, ~U[2026-12-15 12:00:00Z], 3)

    # são 5 pessoas na equipe; no prazo, 1 de 2 da pessoa e 3 de 4 da equipe
    assert report(ctx.member, :week).profile == %{
             tasks: {3, 1.0},
             on_time: {50.0, 75.0},
             hours: {2.0, 1.0},
             days: {1, 0.4}
           }

    assert {:ok, %{profile: nil}} = Performance.report(ctx.member, :team, :week, @now)
  end

  test "quem saiu da equipe conta nos totais, mas não na média nem na escolha", ctx do
    delivered(ctx.member, @now, ~D[2026-12-15])
    delivered(ctx.other, @now, ~D[2026-12-20])
    delivered(ctx.other, @now, ~D[2026-12-20])
    visit(ctx.member, ~U[2026-12-14 12:00:00Z], 2)
    visit(ctx.other, ~U[2026-12-15 12:00:00Z], 8)
    {:ok, _} = Accounts.deactivate_user_by(ctx.captain, ctx.other, "Eva")

    {:ok, team} = Performance.report(ctx.captain, :team, :week, @now)
    assert team.tasks == 3 and team.hours == 10.0

    # sobram 4 pessoas; as entregas da Eva não entram na média
    assert report(ctx.member, :week).profile == %{
             tasks: {1, 0.25},
             on_time: {0.0, 0.0},
             hours: {2.0, 0.5},
             days: {1, 0.25}
           }

    assert Enum.map(Performance.list_people(ctx.captain), & &1.name) == ~w(Ana Bia Caio Davi)
    assert {:error, :forbidden} = Performance.report(ctx.captain, ctx.other.id, :week, @now)
  end

  test "os dias do perfil são dias diferentes, no horário de Brasília", ctx do
    visit(ctx.member, ~U[2026-12-14 12:00:00Z], 1)
    visit(ctx.member, ~U[2026-12-14 18:00:00Z], 1)
    # 22h30 do dia 14 em Brasília, já dia 15 em UTC
    visit(ctx.member, ~U[2026-12-15 01:30:00Z], 1)
    visit(ctx.member, ~U[2026-12-15 12:00:00Z], 1)
    # mesmo dia de outra pessoa: conta para ela também
    visit(ctx.other, ~U[2026-12-14 12:00:00Z], 1)

    assert report(ctx.member, :week).profile.days == {2, 0.6}
  end

  test "sem tarefa com prazo, o perfil não tem o eixo do prazo", ctx do
    delivered(ctx.member, @now)
    delivered(ctx.other, @now, ~D[2026-12-16])

    assert report(ctx.member, :week).profile.on_time == nil
    assert report(ctx.other, :week).profile.on_time == {100.0, 100.0}
  end
end

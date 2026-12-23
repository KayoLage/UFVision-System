defmodule Ufvision.PerformanceTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Performance, Tasks}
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
      head: user_fixture(%{role: :sector_head, sector: "Software"}),
      member: user_fixture(%{role: :member, sector: "Software"}),
      other: user_fixture(%{role: :member, sector: "Mecânica"})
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

  test "todos veem a equipe; as horas de outra pessoa, só os capitães", ctx do
    delivered(ctx.member, @now)
    delivered(ctx.other, @now)
    visit(ctx.other, ~U[2026-12-15 12:00:00Z], 4)

    {:ok, team} = Performance.report(ctx.member, :team, :week, @now)
    assert team.tasks == 2 and team.hours == 4.0
    assert %{tasks: 1, hours: nil} = Enum.find(team.sectors, &(&1.name == "Mecânica"))
    assert {:error, :forbidden} = Performance.report(ctx.member, ctx.other.id, :week, @now)

    {:ok, team} = Performance.report(ctx.head, :team, :week, @now)
    assert %{hours: 4.0} = Enum.find(team.sectors, &(&1.name == "Mecânica"))

    assert {:ok, %{tasks: 1, hours: 4.0}} =
             Performance.report(ctx.head, ctx.other.id, :week, @now)
  end
end

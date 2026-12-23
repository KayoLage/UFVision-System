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

  test "separa por semana de Brasília e deixa de fora o que é anterior", ctx do
    # sábado 23h30 em Brasília, já domingo em UTC: ainda é a semana anterior
    delivered(ctx.member, ~U[2026-12-13 02:30:00Z])
    delivered(ctx.member, ~U[2026-12-13 03:30:00Z])
    delivered(ctx.member, ~U[2026-12-06 02:59:59Z])
    visit(ctx.member, ~U[2026-12-07 12:00:00Z], 3)
    visit(ctx.member, ~U[2026-12-15 12:00:00Z], 2)

    {:ok, report} = Performance.report(ctx.member, ctx.member.id, 2, @now)

    assert [
             %{start: ~D[2026-12-06], tasks: 1, hours: 3.0},
             %{start: ~D[2026-12-13], tasks: 1, hours: 2.0}
           ] = report.weeks

    assert report.tasks == 2 and report.hours == 5.0
  end

  test "no prazo: o próprio dia do prazo ainda conta", ctx do
    delivered(ctx.member, ~U[2026-12-15 23:00:00Z], ~D[2026-12-15])
    delivered(ctx.member, ~U[2026-12-16 12:00:00Z], ~D[2026-12-15])
    delivered(ctx.member, ~U[2026-12-16 12:00:00Z])

    {:ok, report} = Performance.report(ctx.member, ctx.member.id, 4, @now)
    assert {report.on_time, report.with_deadline, report.tasks} == {1, 2, 3}
  end

  test "todos veem a equipe; as horas de outra pessoa, só os capitães", ctx do
    delivered(ctx.member, @now)
    delivered(ctx.other, @now)
    visit(ctx.other, ~U[2026-12-15 12:00:00Z], 4)

    {:ok, team} = Performance.report(ctx.member, :team, 4, @now)
    assert team.tasks == 2 and team.hours == 4.0
    assert %{tasks: 1, hours: nil} = Enum.find(team.sectors, &(&1.name == "Mecânica"))
    assert {:error, :forbidden} = Performance.report(ctx.member, ctx.other.id, 4, @now)

    {:ok, team} = Performance.report(ctx.head, :team, 4, @now)
    assert %{hours: 4.0} = Enum.find(team.sectors, &(&1.name == "Mecânica"))
    assert {:ok, %{tasks: 1, hours: 4.0}} = Performance.report(ctx.head, ctx.other.id, 4, @now)
  end
end

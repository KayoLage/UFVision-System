defmodule Ufvision.AttendanceReportTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance
  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Repo

  # quinta-feira 03/12/2026, 12:30 em Brasília
  @now ~U[2026-12-03 15:30:00Z]

  defp insert_entry(user, clock_in, clock_out) do
    Repo.insert!(%TimeEntry{user_id: user.id, clock_in_at: clock_in, clock_out_at: clock_out})
  end

  defp row_for(report, user), do: Enum.find(report, &(&1.user.id == user.id))

  describe "permissão de visibilidade" do
    test "membro vê somente a si mesmo" do
      member = user_fixture(%{role: :member})
      other = user_fixture(%{role: :member})
      insert_entry(other, ~U[2026-12-03 11:00:00Z], ~U[2026-12-03 12:00:00Z])

      report = Attendance.hours_report(member, :all, @now)

      assert [%{user: %{id: id}}] = report
      assert id == member.id
    end

    test "capitão vê todos os membros" do
      captain = user_fixture(%{role: :captain})
      a = user_fixture(%{role: :member})
      b = user_fixture(%{role: :sector_head})

      ids = captain |> Attendance.hours_report(:all, @now) |> Enum.map(& &1.user.id)

      assert Enum.sort(ids) == Enum.sort([captain.id, a.id, b.id])
    end

    test "quem saiu da equipe só aparece nos períodos em que foi à sede" do
      captain = user_fixture(%{name: "Ana", role: :captain, sector: "Capitania"})
      gone = user_fixture(%{name: "Eva"})
      # 2h em novembro
      insert_entry(gone, ~U[2026-11-10 11:00:00Z], ~U[2026-11-10 13:00:00Z])
      {:ok, _} = Ufvision.Accounts.deactivate_user_by(captain, gone, "Eva")

      names = fn period ->
        for row <- Attendance.hours_report(captain, period, @now), do: {row.user.name, row.hours}
      end

      assert names.(:month) == [{"Ana", 0.0}]
      assert names.(:all) == [{"Eva", 2.0}, {"Ana", 0.0}]
    end

    test "chefe de setor vê todos os membros" do
      head = user_fixture(%{role: :sector_head})
      a = user_fixture(%{role: :member})

      ids = head |> Attendance.hours_report(:all, @now) |> Enum.map(& &1.user.id)

      assert Enum.sort(ids) == Enum.sort([head.id, a.id])
    end
  end

  describe "períodos" do
    setup do
      user = user_fixture(%{role: :member})
      # 2h (esta semana e mês)
      insert_entry(user, ~U[2026-12-03 11:00:00Z], ~U[2026-12-03 13:00:00Z])
      # 3h (esta semana e mês)
      insert_entry(user, ~U[2026-12-01 12:00:00Z], ~U[2026-12-01 15:00:00Z])
      # 1h (semana, mês anterior)
      insert_entry(user, ~U[2026-11-30 13:00:00Z], ~U[2026-11-30 14:00:00Z])
      # 2h (fora de semana e mês)
      insert_entry(user, ~U[2026-11-20 12:00:00Z], ~U[2026-11-20 14:00:00Z])
      %{user: user}
    end

    test "semana (desde o domingo)", %{user: user} do
      [row] = Attendance.hours_report(user, :week, @now)
      assert row.visits == 3
      assert_in_delta row.hours, 6.0, 0.0001
    end

    test "mês", %{user: user} do
      [row] = Attendance.hours_report(user, :month, @now)
      assert row.visits == 2
      assert_in_delta row.hours, 5.0, 0.0001
    end

    test "tudo", %{user: user} do
      [row] = Attendance.hours_report(user, :all, @now)
      assert row.visits == 4
      assert_in_delta row.hours, 8.0, 0.0001
    end
  end

  describe "ordenação e status" do
    test "ordena de quem tem mais horas para quem tem menos" do
      captain = user_fixture(%{role: :captain})
      m1 = user_fixture(%{role: :member})
      m2 = user_fixture(%{role: :member})
      # 3h
      insert_entry(m1, ~U[2026-12-03 11:00:00Z], ~U[2026-12-03 14:00:00Z])
      # 1h
      insert_entry(m2, ~U[2026-12-03 11:00:00Z], ~U[2026-12-03 12:00:00Z])

      ids = captain |> Attendance.hours_report(:week, @now) |> Enum.map(& &1.user.id)

      assert ids == [m1.id, m2.id, captain.id]
    end

    test "on_site vale para quem tem registro aberto, mesmo de antes do período" do
      captain = user_fixture(%{role: :captain})
      member = user_fixture(%{role: :member})
      # entrou no sábado às 20h (Brasília) e ainda não saiu; agora é domingo 00h30,
      # então a visita é da semana anterior, mas o membro está "na sede" (< 12h)
      insert_entry(member, ~U[2026-12-05 23:00:00Z], nil)
      now = ~U[2026-12-06 03:30:00Z]

      report = Attendance.hours_report(captain, :week, now)
      row = row_for(report, member)

      assert row.on_site
      assert row.visits == 0
      refute row_for(report, captain).on_site
    end
  end
end

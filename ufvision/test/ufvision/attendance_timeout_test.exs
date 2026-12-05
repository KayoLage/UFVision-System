defmodule Ufvision.AttendanceTimeoutTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance
  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Repo

  @entrada ~U[2026-12-03 09:00:00Z]

  setup do
    %{user: user_fixture()}
  end

  defp open_entry(user, clock_in \\ @entrada) do
    Repo.insert!(%TimeEntry{user_id: user.id, clock_in_at: clock_in})
  end

  test "o limite é de 12 horas" do
    assert Attendance.max_open_hours() == 12
  end

  describe "close_stale_entries/1" do
    test "fecha registro aberto há mais de 12h, com saída = entrada + 12h", %{user: user} do
      entry = open_entry(user)

      assert Attendance.close_stale_entries(~U[2026-12-04 09:00:01Z]) == 1

      closed = Repo.get!(TimeEntry, entry.id)
      assert closed.auto_closed
      assert DateTime.compare(closed.clock_out_at, ~U[2026-12-03 21:00:00Z]) == :eq
    end

    test "não mexe em registro com menos de 12h (nem exatamente 12h... a partir dela fecha)",
         %{user: user} do
      entry = open_entry(user)

      assert Attendance.close_stale_entries(~U[2026-12-03 20:59:59Z]) == 0
      refute Repo.get!(TimeEntry, entry.id).auto_closed
      assert is_nil(Repo.get!(TimeEntry, entry.id).clock_out_at)

      assert Attendance.close_stale_entries(~U[2026-12-03 21:00:00Z]) == 1
    end

    test "não toca em registros já fechados manualmente", %{user: user} do
      saida = ~U[2026-12-03 11:00:00Z]

      entry =
        Repo.insert!(%TimeEntry{user_id: user.id, clock_in_at: @entrada, clock_out_at: saida})

      assert Attendance.close_stale_entries(~U[2026-12-10 00:00:00Z]) == 0
      reloaded = Repo.get!(TimeEntry, entry.id)
      refute reloaded.auto_closed
      assert DateTime.compare(reloaded.clock_out_at, saida) == :eq
    end

    test "é idempotente", %{user: user} do
      open_entry(user)
      assert Attendance.close_stale_entries(~U[2026-12-05 00:00:00Z]) == 1
      assert Attendance.close_stale_entries(~U[2026-12-05 00:00:00Z]) == 0
    end
  end

  describe "integração com o ponto" do
    test "uma entrada esquecida não impede registrar nova entrada", %{user: user} do
      open_entry(user)

      assert {:ok, novo} = Attendance.clock_in(user, ~U[2026-12-04 09:00:00Z])
      assert is_nil(novo.clock_out_at)
      assert Attendance.get_open_entry(user, ~U[2026-12-04 09:00:00Z]).id == novo.id
    end

    test "a visita esquecida conta só 12h nas horas", %{user: user} do
      open_entry(user)
      now = ~U[2026-12-04 09:00:00Z]

      assert [%{hours: hours, on_site: false}] = Attendance.hours_report(user, :all, now)
      assert hours == 12.0
    end

    test "get_open_entry devolve nil depois do timeout", %{user: user} do
      open_entry(user)
      assert Attendance.get_open_entry(user, ~U[2026-12-04 09:00:00Z]) == nil
    end

    test "clock_out depois do timeout diz que não há entrada aberta", %{user: user} do
      open_entry(user)

      assert {:error, :not_clocked_in} =
               Attendance.clock_out(user, ~U[2026-12-04 09:00:00Z])
    end

    test "dentro das 12h continua em andamento", %{user: user} do
      open_entry(user)
      now = ~U[2026-12-03 15:00:00Z]

      assert %TimeEntry{auto_closed: false} = Attendance.get_open_entry(user, now)
    end
  end
end

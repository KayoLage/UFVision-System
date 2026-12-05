defmodule Ufvision.AttendanceTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance
  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Repo

  setup do
    %{user: user_fixture()}
  end

  defp insert_entry(user, clock_in, clock_out) do
    Repo.insert!(%TimeEntry{user_id: user.id, clock_in_at: clock_in, clock_out_at: clock_out})
  end

  describe "clock_in/2" do
    test "cria um registro aberto", %{user: user} do
      assert {:ok, %TimeEntry{clock_out_at: nil} = entry} =
               Attendance.clock_in(user, ~U[2026-12-03 11:00:00Z])

      assert DateTime.compare(entry.clock_in_at, ~U[2026-12-03 11:00:00Z]) == :eq
      assert Attendance.get_open_entry(user, ~U[2026-12-03 12:00:00Z]).id == entry.id
    end

    test "descarta microssegundos (a coluna é utc_datetime)", %{user: user} do
      {:ok, entry} = Attendance.clock_in(user, ~U[2026-12-03 11:00:00.123456Z])
      assert entry.clock_in_at.microsecond == {0, 0}
    end

    test "não permite duas entradas abertas para o mesmo usuário", %{user: user} do
      assert {:ok, _} = Attendance.clock_in(user)
      assert {:error, :already_clocked_in} = Attendance.clock_in(user)
      assert length(Attendance.list_entries(user)) == 1
    end

    test "usuários diferentes podem estar na sede ao mesmo tempo", %{user: user} do
      other = user_fixture()
      assert {:ok, _} = Attendance.clock_in(user)
      assert {:ok, _} = Attendance.clock_in(other)
    end
  end

  describe "clock_out/2" do
    test "fecha o registro aberto", %{user: user} do
      {:ok, _} = Attendance.clock_in(user, ~U[2026-12-03 11:00:00Z])

      assert {:ok, entry} = Attendance.clock_out(user, ~U[2026-12-03 13:30:00Z])
      assert DateTime.compare(entry.clock_out_at, ~U[2026-12-03 13:30:00Z]) == :eq
      assert Attendance.get_open_entry(user) == nil
      assert Attendance.duration_hours(entry) == 2.5
    end

    test "sem entrada aberta devolve erro", %{user: user} do
      assert {:error, :not_clocked_in} = Attendance.clock_out(user)
    end

    test "depois de sair é possível entrar de novo", %{user: user} do
      {:ok, _} = Attendance.clock_in(user, ~U[2026-12-03 11:00:00Z])
      {:ok, _} = Attendance.clock_out(user, ~U[2026-12-03 12:00:00Z])
      assert {:ok, _} = Attendance.clock_in(user, ~U[2026-12-03 14:00:00Z])
      assert length(Attendance.list_entries(user)) == 2
    end

    test "não mexe no registro de outro usuário", %{user: user} do
      other = user_fixture()
      {:ok, _} = Attendance.clock_in(other)

      assert {:error, :not_clocked_in} = Attendance.clock_out(user)
      assert Attendance.get_open_entry(other)
    end

    test "o banco recusa saída anterior à entrada", %{user: user} do
      {:ok, _} = Attendance.clock_in(user, ~U[2026-12-03 11:00:00Z])

      assert {:error, changeset} = Attendance.clock_out(user, ~U[2026-12-03 10:00:00Z])
      assert "a saída não pode ser anterior à entrada" in errors_on(changeset).clock_out_at
    end
  end

  describe "duration_seconds/2" do
    test "registro aberto conta até o instante informado" do
      entry = %TimeEntry{clock_in_at: ~U[2026-12-03 11:00:00Z], clock_out_at: nil}
      assert Attendance.duration_seconds(entry, ~U[2026-12-03 12:30:00Z]) == 5400
    end

    test "registro fechado ignora o instante atual" do
      entry = %TimeEntry{
        clock_in_at: ~U[2026-12-03 11:00:00Z],
        clock_out_at: ~U[2026-12-03 12:00:00Z]
      }

      assert Attendance.duration_seconds(entry, ~U[2030-01-01 00:00:00Z]) == 3600
    end
  end

  describe "list_entries/1" do
    test "mais recentes primeiro e só os do próprio usuário", %{user: user} do
      other = user_fixture()
      old = insert_entry(user, ~U[2026-12-01 11:00:00Z], ~U[2026-12-01 12:00:00Z])
      new = insert_entry(user, ~U[2026-12-02 11:00:00Z], ~U[2026-12-02 12:00:00Z])
      _theirs = insert_entry(other, ~U[2026-12-03 11:00:00Z], ~U[2026-12-03 12:00:00Z])

      assert Enum.map(Attendance.list_entries(user), & &1.id) == [new.id, old.id]
    end
  end

  describe "summary/2" do
    test "soma hoje, semana (domingo a sábado) e mês no horário de Brasília", %{user: user} do
      # 15:30 UTC = quinta-feira 12:30 em Brasília
      now = ~U[2026-12-03 15:30:00Z]

      # hoje: 2h
      insert_entry(user, ~U[2026-12-03 11:00:00Z], ~U[2026-12-03 13:00:00Z])
      # terça (mesma semana e mesmo mês): 3h
      insert_entry(user, ~U[2026-12-01 12:00:00Z], ~U[2026-12-01 15:00:00Z])
      # segunda 30/11: mesma semana, mas MÊS anterior: 1h
      insert_entry(user, ~U[2026-11-30 13:00:00Z], ~U[2026-11-30 14:00:00Z])
      # semana passada: não entra em nada
      insert_entry(user, ~U[2026-11-20 12:00:00Z], ~U[2026-11-20 14:00:00Z])
      # em andamento: entrou 11:30 em Brasília, conta 1h até "agora"
      insert_entry(user, ~U[2026-12-03 14:30:00Z], nil)

      summary = Attendance.summary(user, now)

      assert_in_delta summary.today, 3.0, 0.0001
      assert_in_delta summary.week, 7.0, 0.0001
      assert_in_delta summary.month, 6.0, 0.0001
    end

    test "'hoje' usa o dia de Brasília, não o dia UTC", %{user: user} do
      # Agora são 00:30 de sexta (04/12) em Brasília = 03:30 UTC.
      now = ~U[2026-12-04 03:30:00Z]

      # Entrada às 23:30 de quinta em Brasília (02:30 UTC de 04/12): 30 min.
      # Em UTC já seria "dia 4", mas em Brasília ainda é quinta -> não é "hoje".
      insert_entry(user, ~U[2026-12-04 02:30:00Z], ~U[2026-12-04 03:00:00Z])

      summary = Attendance.summary(user, now)

      assert_in_delta summary.today, 0.0, 0.0001
      assert_in_delta summary.week, 0.5, 0.0001
      assert_in_delta summary.month, 0.5, 0.0001
    end

    test "sem registros tudo é zero", %{user: user} do
      assert %{today: +0.0, week: +0.0, month: +0.0} = Attendance.summary(user)
    end

    test "não soma registros de outros usuários", %{user: user} do
      other = user_fixture()
      now = ~U[2026-12-03 15:30:00Z]
      insert_entry(other, ~U[2026-12-03 11:00:00Z], ~U[2026-12-03 13:00:00Z])

      assert_in_delta Attendance.summary(user, now).today, 0.0, 0.0001
    end
  end
end

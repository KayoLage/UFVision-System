defmodule Ufvision.AttendanceEditTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Accounts, Attendance}
  alias Ufvision.Attendance.{EntryEdit, TimeEntry}
  alias Ufvision.Repo

  # Quinta 03/12/2026, 12:30 em Brasília
  @now ~U[2026-12-03 15:30:00Z]
  @motivo "Esqueceu de bater a saída ao sair da sede"

  setup do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})
    head = user_fixture(%{role: :sector_head, sector: "Software"})
    member = user_fixture(%{role: :member, sector: "Software"})
    other_member = user_fixture(%{role: :member, sector: "Mecânica"})
    # visita de 09:00 às 11:00 (Brasília) de 02/12 = 12:00Z às 14:00Z
    entry =
      Repo.insert!(%TimeEntry{
        user_id: member.id,
        clock_in_at: ~U[2026-12-02 12:00:00Z],
        clock_out_at: ~U[2026-12-02 14:00:00Z]
      })

    %{captain: captain, head: head, member: member, other_member: other_member, entry: entry}
  end

  defp attrs(overrides \\ %{}) do
    Map.merge(
      %{"clock_in" => "2026-12-02T09:00", "clock_out" => "2026-12-02T13:00", "reason" => @motivo},
      overrides
    )
  end

  describe "Accounts.can_manage_hours?/2" do
    test "capitão gerencia qualquer um, menos a si mesmo", c do
      assert Accounts.can_manage_hours?(c.captain, c.member)
      assert Accounts.can_manage_hours?(c.captain, c.other_member)
      assert Accounts.can_manage_hours?(c.captain, c.head)
      refute Accounts.can_manage_hours?(c.captain, c.captain)
    end

    test "chefe gerencia só membros do próprio setor", c do
      assert Accounts.can_manage_hours?(c.head, c.member)
      refute Accounts.can_manage_hours?(c.head, c.other_member)
      refute Accounts.can_manage_hours?(c.head, c.head)
      refute Accounts.can_manage_hours?(c.head, c.captain)
    end

    test "chefe não gerencia outro chefe do mesmo setor" do
      a = user_fixture(%{role: :sector_head, sector: "Software"})
      b = user_fixture(%{role: :sector_head, sector: "Software"})
      refute Accounts.can_manage_hours?(a, b)
    end

    test "membro não gerencia ninguém", c do
      refute Accounts.can_manage_hours?(c.member, c.member)
      refute Accounts.can_manage_hours?(c.member, c.other_member)
    end
  end

  describe "update_entry/4" do
    test "corrige horários (Brasília -> UTC) e grava a auditoria", c do
      assert {:ok, updated} = Attendance.update_entry(c.head, c.entry, attrs(), @now)

      # 13:00 em Brasília = 16:00Z
      assert DateTime.compare(updated.clock_out_at, ~U[2026-12-02 16:00:00Z]) == :eq

      assert [edit] = Repo.all(EntryEdit)
      assert edit.action == :edited
      assert edit.editor_id == c.head.id
      assert edit.reason == @motivo
      assert DateTime.compare(edit.old_clock_out_at, ~U[2026-12-02 14:00:00Z]) == :eq
      assert DateTime.compare(edit.new_clock_out_at, ~U[2026-12-02 16:00:00Z]) == :eq
    end

    test "exige justificativa", c do
      assert {:error, changeset} =
               Attendance.update_entry(c.head, c.entry, attrs(%{"reason" => ""}), @now)

      assert %{reason: [_ | _]} = errors_on(changeset)
      assert Repo.all(EntryEdit) == []
    end

    test "justificativa curta demais é recusada", c do
      assert {:error, changeset} =
               Attendance.update_entry(c.head, c.entry, attrs(%{"reason" => "erro"}), @now)

      assert %{reason: [_ | _]} = errors_on(changeset)
    end

    test "saída antes da entrada é recusada", c do
      assert {:error, changeset} =
               Attendance.update_entry(
                 c.head,
                 c.entry,
                 attrs(%{"clock_out" => "2026-12-02T08:00"}),
                 @now
               )

      assert %{clock_out: ["a saída deve ser depois da entrada"]} = errors_on(changeset)
    end

    test "visita acima de 24h é recusada", c do
      assert {:error, changeset} =
               Attendance.update_entry(
                 c.head,
                 c.entry,
                 attrs(%{"clock_out" => "2026-12-03T10:00"}),
                 @now
               )

      assert %{clock_out: [msg]} = errors_on(changeset)
      assert msg =~ "24h"
    end

    test "horário no futuro é recusado", c do
      assert {:error, changeset} =
               Attendance.update_entry(
                 c.head,
                 c.entry,
                 attrs(%{"clock_in" => "2026-12-03T12:00", "clock_out" => "2026-12-03T20:00"}),
                 @now
               )

      assert %{clock_out: ["não pode estar no futuro"]} = errors_on(changeset)
    end

    test "recusa sobreposição com outro registro do mesmo membro", c do
      Repo.insert!(%TimeEntry{
        user_id: c.member.id,
        clock_in_at: ~U[2026-12-02 15:00:00Z],
        clock_out_at: ~U[2026-12-02 18:00:00Z]
      })

      # nova saída 13:00 Brasília = 16:00Z invade o registro das 15:00Z
      assert {:error, changeset} = Attendance.update_entry(c.head, c.entry, attrs(), @now)
      assert %{clock_in: [msg]} = errors_on(changeset)
      assert msg =~ "sobrepõe"
    end

    test "chefe de outro setor não pode", c do
      other_head = user_fixture(%{role: :sector_head, sector: "Mecânica"})
      assert {:error, :forbidden} = Attendance.update_entry(other_head, c.entry, attrs(), @now)
      assert Repo.all(EntryEdit) == []
    end

    test "o próprio membro não pode corrigir o seu ponto", c do
      assert {:error, :forbidden} = Attendance.update_entry(c.member, c.entry, attrs(), @now)
    end

    test "capitão pode corrigir membro de qualquer setor", c do
      assert {:ok, _} = Attendance.update_entry(c.captain, c.entry, attrs(), @now)
    end

    test "registro em andamento não pode ser corrigido", c do
      open =
        Repo.insert!(%TimeEntry{
          user_id: c.other_member.id,
          clock_in_at: ~U[2026-12-03 14:00:00Z]
        })

      assert {:error, :open_entry} = Attendance.update_entry(c.captain, open, attrs(), @now)
    end

    test "corrigir um registro fechado automaticamente limpa a marca", c do
      auto =
        Repo.insert!(%TimeEntry{
          user_id: c.member.id,
          clock_in_at: ~U[2026-11-30 12:00:00Z],
          clock_out_at: ~U[2026-12-01 00:00:00Z],
          auto_closed: true
        })

      params = attrs(%{"clock_in" => "2026-11-30T09:00", "clock_out" => "2026-11-30T17:00"})
      assert {:ok, updated} = Attendance.update_entry(c.head, auto, params, @now)
      refute updated.auto_closed
    end

    test "as horas do relatório refletem a correção", c do
      {:ok, _} = Attendance.update_entry(c.head, c.entry, attrs(), @now)

      assert %{hours: hours} =
               c.captain
               |> Attendance.hours_report(:all, @now)
               |> Enum.find(&(&1.user.id == c.member.id))

      assert hours == 4.0
    end
  end

  describe "create_entry/4" do
    test "cria registro manual com auditoria :created", c do
      params = attrs(%{"clock_in" => "2026-12-01T09:00", "clock_out" => "2026-12-01T12:00"})

      assert {:ok, entry} = Attendance.create_entry(c.head, c.member, params, @now)
      assert entry.user_id == c.member.id

      assert [%EntryEdit{action: :created, old_clock_in_at: nil}] =
               Repo.all(from ed in EntryEdit, where: ed.time_entry_id == ^entry.id)
    end

    test "exige justificativa", c do
      params =
        attrs(%{
          "reason" => "",
          "clock_in" => "2026-12-01T09:00",
          "clock_out" => "2026-12-01T12:00"
        })

      assert {:error, %Ecto.Changeset{}} = Attendance.create_entry(c.head, c.member, params, @now)
    end

    test "chefe não cria registro para outro setor", c do
      assert {:error, :forbidden} = Attendance.create_entry(c.head, c.other_member, attrs(), @now)
    end

    test "não cria sobreposto a registro existente", c do
      assert {:error, changeset} = Attendance.create_entry(c.head, c.member, attrs(), @now)
      assert %{clock_in: [_ | _]} = errors_on(changeset)
    end
  end

  describe "list_edits/1" do
    test "devolve só o histórico do membro, mais recente primeiro", c do
      {:ok, _} = Attendance.update_entry(c.head, c.entry, attrs(), @now)
      assert [%EntryEdit{editor: %{id: id}}] = Attendance.list_edits(c.member)
      assert id == c.head.id
      assert Attendance.list_edits(c.other_member) == []
    end
  end
end

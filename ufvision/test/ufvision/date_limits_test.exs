defmodule Ufvision.DateLimitsTest do
  @moduledoc """
  Varredura das datas digitadas: as mesmas datas ruins em todos os formulários.
  Cada um é chamado pelo contexto, como as telas fazem.
  """
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Absences, Attendance, Meetings, Recruitment, Tasks}
  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Recruitment.Notice

  # quarta-feira, 23/12/2026, 15h em Brasília
  @now ~U[2026-12-23 18:00:00Z]
  @today ~D[2026-12-23]

  @future [:task, :meeting, :notice_open, :notice_close]
  @past [:absence, :entry, :entry_edit]

  setup do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})
    member = user_fixture(%{sector: "Software"})

    entry =
      Repo.insert!(%TimeEntry{
        user_id: member.id,
        clock_in_at: ~U[2026-12-01 12:00:00Z],
        clock_out_at: ~U[2026-12-01 14:00:00Z]
      })

    %{captain: captain, member: member, entry: entry}
  end

  # Salva com `date` no campo de data do formulário; devolve o erro dele, ou :ok.
  defp save(:task, date, ctx) do
    ctx.captain
    |> Tasks.create_task(%{"title" => "Voo", "sector" => "Software", "due_on" => date}, @today)
    |> outcome(:due_on)
  end

  defp save(:meeting, date, ctx) do
    attrs = %{
      "title" => "Geral",
      "starts_at_local" => "#{date}T23:00",
      "sector_names" => ["Software"]
    }

    ctx.captain |> Meetings.create_meeting(attrs, @now) |> outcome(:starts_at_local)
  end

  defp save(:notice_open, date, ctx), do: save_notice(ctx, date, "2028-12-23", :opens_on)
  defp save(:notice_close, date, ctx), do: save_notice(ctx, "2026-12-23", date, :closes_on)

  defp save(:absence, date, ctx) do
    attrs = %{"meeting_date" => date, "reason" => "Consulta médica marcada."}
    ctx.member |> Absences.create_justification(attrs, @now) |> outcome(:meeting_date)
  end

  defp save(:entry, date, ctx),
    do:
      ctx.captain |> Attendance.create_entry(ctx.member, entry(date), @now) |> outcome(:clock_in)

  defp save(:entry_edit, date, ctx),
    do: ctx.captain |> Attendance.update_entry(ctx.entry, entry(date), @now) |> outcome(:clock_in)

  defp save_notice(ctx, opens_on, closes_on, field) do
    attrs = %{
      "title" => "Processo Seletivo",
      "opens_on" => opens_on,
      "closes_on" => closes_on,
      "notice_url" => "https://exemplo.com/edital.pdf"
    }

    ctx.captain |> Recruitment.save_notice(%Notice{}, attrs, @today) |> outcome(field)
  end

  defp entry(date) do
    %{
      "clock_in" => "#{date}T08:00",
      "clock_out" => "#{date}T10:00",
      "reason" => "Esqueceu de bater o ponto na sede"
    }
  end

  defp outcome({:ok, _}, _field), do: :ok

  defp outcome({:error, changeset}, field) do
    assert [message] = errors_on(changeset)[field], inspect(changeset.errors)
    message
  end

  test "nenhum formulário aceita ano absurdo", ctx do
    for form <- @future ++ @past,
        date <- ["0026-12-23", "2005-08-22", "2205-12-23", "9999-12-31"] do
      assert save(form, date, ctx) != :ok, "#{form} aceitou #{date}"
    end
  end

  test "o que ainda vai acontecer: de hoje até 2 anos", ctx do
    for form <- @future do
      assert save(form, "2026-12-22", ctx) =~ ~r/antes de hoje|já passou/
      assert save(form, "2026-12-23", ctx) == :ok
      assert save(form, "2028-12-23", ctx) == :ok
      assert save(form, "2028-12-24", ctx) =~ "confira o ano"
    end
  end

  test "o que já aconteceu: de 2 anos atrás até hoje", ctx do
    for form <- @past do
      assert save(form, "2026-12-24", ctx) =~ "futuro"
      assert save(form, "2026-12-23", ctx) == :ok
      # libera o horário para o próximo formulário
      if form == :entry, do: Repo.delete_all(from e in TimeEntry, where: e.id != ^ctx.entry.id)
      if form == :entry_edit, do: assert(save(form, "2024-12-23", ctx) == :ok)
      assert save(form, "2024-12-22", ctx) =~ "confira o ano"
    end
  end

  test "hoje é o dia de Brasília, não o do servidor", ctx do
    # 22h30 de 23/12 em Brasília; no servidor (UTC) já é dia 24
    late = ~U[2026-12-24 01:30:00Z]
    attrs = %{"meeting_date" => "2026-12-24", "reason" => "Consulta médica marcada."}
    assert {:error, _} = Absences.create_justification(ctx.member, attrs, late)

    meeting = %{"title" => "Geral", "sector_names" => ["Software"]}
    meeting = Map.put(meeting, "starts_at_local", "2026-12-23T22:45")
    assert {:ok, _} = Meetings.create_meeting(ctx.captain, meeting, late)
  end

  test "a tarefa atrasada ainda pode ser corrigida; o prazo novo, não pode ser antigo", ctx do
    attrs = %{"title" => "Voo", "sector" => "Software", "due_on" => "2026-12-23"}
    {:ok, task} = Tasks.create_task(ctx.captain, attrs, @today)
    later = ~D[2027-01-15]

    # a tela manda o prazo antigo de novo, sem mudança
    attrs = %{"title" => "Voo longo", "due_on" => "2026-12-23"}
    assert {:ok, task} = Tasks.update_task(ctx.captain, task, attrs, later)
    assert {:error, _} = Tasks.update_task(ctx.captain, task, %{"due_on" => "2027-01-14"}, later)
    assert {:ok, _} = Tasks.update_task(ctx.captain, task, %{"due_on" => ""}, later)
  end
end

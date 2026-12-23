defmodule Ufvision.AdvisorTest do
  @moduledoc "O orientador acompanha tudo, não altera nada e não conta como membro."
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Absences, Accounts, Attendance, Meetings, Performance, Tasks}

  # 15:00 UTC = 12:00 em Brasília, quarta-feira
  @now ~U[2026-12-23 15:00:00Z]

  setup do
    %{
      captain: user_fixture(%{role: :captain, sector: "Capitania"}),
      head: user_fixture(%{role: :sector_head, sector: "Software"}),
      member: user_fixture(%{sector: "Software"}),
      advisor: user_fixture(%{role: :advisor, sector: nil})
    }
  end

  defp account(sector),
    do: %{"name" => "Prof. Lia", "email" => unique_user_email(), "sector" => sector}

  defp task(actor, attrs \\ %{}) do
    {:ok, task} =
      Tasks.create_task(actor, Map.merge(%{"title" => "Voar", "sector" => "Software"}, attrs))

    task
  end

  defp meeting(actor) do
    attrs = %{
      "title" => "Alinhamento",
      "starts_at_local" => "2026-12-23T18:00",
      "sector_names" => ["Software"]
    }

    Meetings.create_meeting(actor, attrs, @now)
  end

  describe "cadastro e troca de cargo" do
    test "só o capitão geral cria, sem setor, e pode haver mais de um", ctx do
      assert {:ok, first, _} = Accounts.create_user_by(ctx.captain, account("Orientador"))
      assert {:ok, second, _} = Accounts.create_user_by(ctx.captain, account("Orientador"))
      assert {first.role, first.sector} == {:advisor, nil}
      assert {second.role, second.sector} == {:advisor, nil}
      assert Accounts.position_label(first) == "Orientador"

      assert {:ok, created, _} = Accounts.create_user_by(ctx.head, account("Orientador"))
      assert {created.role, created.sector} == {:member, "Software"}
    end

    test "virar orientador deixa o cargo vago, e dá para voltar", ctx do
      assert {:ok, user, []} =
               Accounts.change_position_by(ctx.captain, ctx.head, %{"sector" => "Orientador"})

      assert {user.role, user.sector} == {:advisor, nil}
      assert %{holder: nil} = Enum.find(Accounts.list_captaincies(), &(&1.sector == "Software"))
      assert Accounts.position_params(user) == %{"sector" => "Orientador"}

      assert {:ok, user, []} =
               Accounts.change_position_by(ctx.captain, user, %{"sector" => "Gestão"})

      assert {user.role, user.sector} == {:member, "Gestão"}
    end

    test "desativar e reativar mantém o cargo", ctx do
      {:ok, gone} =
        Accounts.deactivate_user_by(ctx.captain, ctx.advisor, Accounts.display_name(ctx.advisor))

      refute Accounts.active?(gone)
      assert {:ok, back} = Accounts.reactivate_user_by(ctx.captain, gone)
      assert {Accounts.active?(back), back.role, back.sector} == {true, :advisor, nil}
    end

    test "o banco recusa orientador com setor e membro sem setor", ctx do
      for {user, change} <- [{ctx.advisor, [sector: "Software"]}, {ctx.member, [sector: nil]}] do
        assert_raise Ecto.ConstraintError, ~r/users_only_advisor_without_sector/, fn ->
          Repo.transaction(fn -> user |> Ecto.Changeset.change(change) |> Repo.update!() end)
        end
      end
    end
  end

  test "não altera nada", %{advisor: advisor} = ctx do
    task = task(ctx.member)
    {:ok, meeting} = meeting(ctx.head)

    for result <- [
          Tasks.create_task(advisor, %{"title" => "Forjada", "sector" => "Software"}),
          Tasks.update_task(advisor, task, %{"title" => "Forjada"}),
          Tasks.move_task(advisor, task.id, :done),
          Tasks.delete_task(advisor, task),
          meeting(advisor),
          Meetings.update_meeting(advisor, meeting, %{"title" => "Forjada"}, @now),
          Meetings.delete_meeting(advisor, meeting),
          Attendance.clock_in(advisor, @now),
          Absences.create_justification(
            advisor,
            %{"meeting_date" => "2026-12-22", "reason" => "Estava em aula."},
            @now
          ),
          Accounts.create_user_by(advisor, account("Software")),
          Accounts.reset_password_by(advisor, ctx.member),
          Accounts.change_position_by(advisor, ctx.member, %{"sector" => "Gestão"}),
          Accounts.deactivate_user_by(advisor, ctx.member, Accounts.display_name(ctx.member))
        ] do
      assert result == {:error, :forbidden}
    end

    assert [%{title: "Voar", status: :todo}] = Tasks.list_tasks()
    assert [%{title: "Alinhamento"}] = Meetings.list_upcoming(nil, @now)
  end

  test "não recebe tarefa", %{captain: captain, advisor: advisor} do
    attrs = %{"title" => "Voar", "sector" => "Software", "assignee_id" => advisor.id}
    assert {:error, changeset} = Tasks.create_task(captain, attrs)
    assert errors_on(changeset).assignee_id != []
  end

  describe "o que vê" do
    setup ctx do
      # 4 horas na sede, em 22/12
      {:ok, _} = Attendance.clock_in(ctx.member, ~U[2026-12-22 12:00:00Z])
      {:ok, _} = Attendance.clock_out(ctx.member, ~U[2026-12-22 16:00:00Z])
      :ok
    end

    test "horas e faltas da equipe toda; ele mesmo não está na lista de horas", ctx do
      {:ok, _} =
        Absences.create_justification(
          ctx.member,
          %{"meeting_date" => "2026-12-22", "reason" => "Estava em prova."},
          @now
        )

      assert [%{user_id: id}] = Absences.list_justifications(ctx.advisor)
      assert id == ctx.member.id

      for viewer <- [ctx.advisor, ctx.captain] do
        rows = Attendance.hours_report(viewer, :week, @now)
        ids = Enum.map(rows, & &1.user.id)
        assert Enum.sort(ids) == Enum.sort([ctx.captain.id, ctx.head.id, ctx.member.id])
        assert hd(rows).hours == 4.0
      end
    end

    test "o desempenho de cada pessoa e as horas por setor, mas não tem o próprio", ctx do
      people = Enum.map(Performance.list_people(ctx.advisor), & &1.id)
      assert Enum.sort(people) == Enum.sort([ctx.captain.id, ctx.head.id, ctx.member.id])
      refute ctx.advisor.id in Enum.map(Performance.list_people(ctx.captain), & &1.id)

      {:ok, team} = Performance.report(ctx.advisor, :team, :month, @now)
      assert Enum.find(team.sectors, &(&1.name == "Software")).hours == 4.0

      assert {:error, :forbidden} =
               Performance.report(ctx.advisor, ctx.advisor.id, :month, @now)
    end

    test "não entra na média da equipe", ctx do
      # 4 h divididas por três pessoas (capitão geral, capitão de setor e membro)
      {:ok, report} = Performance.report(ctx.advisor, ctx.member.id, :month, @now)
      {hours, average} = report.profile.hours
      assert hours == 4.0
      assert_in_delta average, 1.333, 0.001
    end
  end
end

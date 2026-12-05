defmodule Ufvision.AbsencesTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Absences

  # 03/12/2026, 12:30 em Brasília
  @now ~U[2026-12-03 15:30:00Z]

  defp attrs(overrides) do
    Enum.into(overrides, %{meeting_date: ~D[2026-12-01], reason: "Consulta médica marcada."})
  end

  describe "create_justification/3: validações" do
    test "cria com dados válidos, vinculada ao usuário, com o motivo sem espaços nas pontas" do
      user = user_fixture()

      assert {:ok, j} =
               Absences.create_justification(
                 user,
                 attrs(%{reason: "  Consulta médica marcada.  "}),
                 @now
               )

      assert j.user_id == user.id
      assert j.reason == "Consulta médica marcada."
    end

    test "data é obrigatória" do
      {:error, cs} =
        Absences.create_justification(user_fixture(), attrs(%{meeting_date: nil}), @now)

      assert "é obrigatório" in errors_on(cs).meeting_date
    end

    test "motivo com menos de 10 caracteres é recusado (9 não, 10 sim)" do
      user = user_fixture()

      {:error, cs} = Absences.create_justification(user, attrs(%{reason: "123456789"}), @now)
      assert "escreva pelo menos 10 caracteres" in errors_on(cs).reason

      assert {:ok, _} = Absences.create_justification(user, attrs(%{reason: "1234567890"}), @now)
    end

    test "motivo só com espaços é recusado" do
      {:error, cs} =
        Absences.create_justification(user_fixture(), attrs(%{reason: "            "}), @now)

      assert errors_on(cs).reason != []
    end

    test "motivo muito longo é recusado" do
      {:error, cs} =
        Absences.create_justification(
          user_fixture(),
          attrs(%{reason: String.duplicate("a", 1001)}),
          @now
        )

      assert "use no máximo 1000 caracteres" in errors_on(cs).reason
    end

    test "reunião no futuro é recusada; hoje é aceito" do
      user = user_fixture()

      {:error, cs} =
        Absences.create_justification(user, attrs(%{meeting_date: ~D[2026-12-04]}), @now)

      assert "a reunião não pode estar no futuro" in errors_on(cs).meeting_date

      assert {:ok, _} =
               Absences.create_justification(user, attrs(%{meeting_date: ~D[2026-12-03]}), @now)
    end

    test "'futuro' usa a data de Brasília, não a de UTC" do
      user = user_fixture()
      # 01:15 UTC de 04/12 ainda é 22:15 de 03/12 em Brasília
      late_night = ~U[2026-12-04 01:15:00Z]

      {:error, cs} =
        Absences.create_justification(user, attrs(%{meeting_date: ~D[2026-12-04]}), late_night)

      assert "a reunião não pode estar no futuro" in errors_on(cs).meeting_date

      assert {:ok, _} =
               Absences.create_justification(
                 user,
                 attrs(%{meeting_date: ~D[2026-12-03]}),
                 late_night
               )
    end

    test "não é possível justificar em nome de outro membro" do
      user = user_fixture()
      other = user_fixture()

      forged = %{
        "meeting_date" => "2026-12-01",
        "reason" => "Consulta médica marcada.",
        "user_id" => other.id
      }

      assert {:ok, j} = Absences.create_justification(user, forged, @now)
      assert j.user_id == user.id
    end
  end

  describe "list_justifications/1: visibilidade por cargo" do
    setup do
      member = user_fixture(%{role: :member, name: "Membro A"})
      other = user_fixture(%{role: :member, name: "Membro B"})

      {:ok, mine} =
        Absences.create_justification(member, attrs(%{reason: "Minha justificativa A"}), @now)

      {:ok, theirs} =
        Absences.create_justification(other, attrs(%{reason: "Justificativa do B!!"}), @now)

      %{member: member, other: other, mine: mine, theirs: theirs}
    end

    test "membro vê só as suas", %{member: member, mine: mine} do
      assert [%{id: id}] = Absences.list_justifications(member)
      assert id == mine.id
    end

    test "capitão vê as de todos, com o autor carregado", %{mine: mine, theirs: theirs} do
      captain = user_fixture(%{role: :captain})
      list = Absences.list_justifications(captain)

      assert Enum.sort(Enum.map(list, & &1.id)) == Enum.sort([mine.id, theirs.id])
      assert Enum.all?(list, &is_binary(&1.user.name))
    end

    test "chefe de setor vê as de todos", %{mine: mine, theirs: theirs} do
      head = user_fixture(%{role: :sector_head})
      ids = head |> Absences.list_justifications() |> Enum.map(& &1.id)
      assert Enum.sort(ids) == Enum.sort([mine.id, theirs.id])
    end

    test "mais recentes primeiro", %{member: member} do
      {:ok, newer} =
        Absences.create_justification(member, attrs(%{reason: "Outra mais recente"}), @now)

      assert hd(Absences.list_justifications(member)).id == newer.id
    end
  end
end

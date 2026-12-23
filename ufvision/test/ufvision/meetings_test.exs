defmodule Ufvision.MeetingsTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Absences, Meetings}

  # 15:00 UTC = 12:00 em Brasília, quarta-feira
  @now ~U[2026-12-23 15:00:00Z]

  setup do
    %{
      captain: user_fixture(%{role: :captain, sector: "Capitania"}),
      head: user_fixture(%{role: :sector_head, sector: "Software"}),
      member: user_fixture(%{sector: "Software"}),
      outsider: user_fixture(%{role: :sector_head, sector: "Mecânica"})
    }
  end

  defp attrs(extra \\ %{}) do
    Map.merge(
      %{
        "title" => "Alinhamento",
        "starts_at_local" => "2026-12-23T18:00",
        "duration_minutes" => "60",
        "sector_names" => ["", "Software"]
      },
      extra
    )
  end

  defp meeting_fixture(actor, extra \\ %{}, now \\ @now) do
    {:ok, meeting} = Meetings.create_meeting(actor, attrs(extra), now)
    meeting
  end

  defp titles(meetings), do: Enum.map(meetings, & &1.title)

  describe "create_meeting/3" do
    test "grava em UTC, com os setores convidados e quem marcou", %{head: head} do
      meeting = meeting_fixture(head, %{"sector_names" => ["Software", "Hardware"]})

      assert meeting.starts_at == ~U[2026-12-23 21:00:00Z]
      assert meeting.creator_id == head.id

      assert Enum.map(Meetings.get_meeting(meeting.id).sectors, & &1.name) == [
               "Hardware",
               "Software"
             ]
    end

    test "presencial, online ou os dois, cada um com o seu local ou link", %{head: head} do
      assert %{in_person: true, online: false} = meeting_fixture(head)

      place = %{"location" => "Sala 3", "link" => " meet.google.com/abc "}

      for {in_person, online, location, link} <- [
            {"true", "true", "Sala 3", "https://meet.google.com/abc"},
            {"true", "false", "Sala 3", nil},
            {"false", "true", nil, "https://meet.google.com/abc"}
          ] do
        meeting =
          meeting_fixture(head, Map.merge(place, %{"in_person" => in_person, "online" => online}))

        assert {meeting.location, meeting.link} == {location, link}
      end

      none = attrs(%{"in_person" => "false", "online" => "false"})
      assert {:error, changeset} = Meetings.create_meeting(head, none, @now)
      assert errors_on(changeset).in_person != []
    end

    test "só aceita link http(s), e ignora o link se não for online", %{head: head} do
      for link <- ["javascript:alert(1)", "sala do meet", "https://a b"] do
        online = attrs(%{"online" => "true", "link" => link})
        assert {:error, changeset} = Meetings.create_meeting(head, online, @now)
        assert errors_on(changeset).link != []

        assert %{link: nil} = meeting_fixture(head, %{"online" => "false", "link" => link})
      end
    end

    test "membro não marca", %{member: member} do
      assert {:error, :forbidden} = Meetings.create_meeting(member, attrs(), @now)
    end

    test "valida horário, setores e duração", %{head: head} do
      for {extra, field} <- [
            {%{"starts_at_local" => "2026-12-23T11:59"}, :starts_at_local},
            {%{"starts_at_local" => ""}, :starts_at_local},
            {%{"sector_names" => [""]}, :sector_names},
            {%{"sector_names" => ["Inexistente"]}, :sector_names},
            {%{"duration_minutes" => "5"}, :duration_minutes},
            {%{"title" => "  "}, :title}
          ] do
        assert {:error, changeset} = Meetings.create_meeting(head, attrs(extra), @now)
        assert Map.has_key?(errors_on(changeset), field), "esperava erro em #{field}"
      end
    end
  end

  describe "update_meeting/4 e delete_meeting/2" do
    test "só quem marcou e o capitão", ctx do
      meeting = Meetings.get_meeting(meeting_fixture(ctx.head).id)

      for actor <- [ctx.member, ctx.outsider] do
        assert {:error, :forbidden} = Meetings.update_meeting(actor, meeting, attrs(), @now)
        assert {:error, :forbidden} = Meetings.delete_meeting(actor, meeting)
      end

      changes = %{"title" => "Novo nome", "sector_names" => ["Gestão"]}
      assert {:ok, meeting} = Meetings.update_meeting(ctx.head, meeting, attrs(changes), @now)
      assert meeting.title == "Novo nome"
      assert Enum.map(meeting.sectors, & &1.name) == ["Gestão"]

      assert {:ok, _} = Meetings.delete_meeting(ctx.captain, meeting)
      assert Meetings.get_meeting(meeting.id) == nil
      assert {:ok, _} = Meetings.delete_meeting(ctx.captain, meeting)
    end

    test "quem marcou perde a edição se deixar de ser chefe", ctx do
      meeting = meeting_fixture(ctx.head)
      refute Meetings.can_manage?(%{ctx.head | role: :member}, meeting)
    end

    test "dá para corrigir a pauta depois, sem mudar o horário que já passou", %{head: head} do
      meeting = Meetings.get_meeting(meeting_fixture(head).id)
      later = ~U[2026-12-30 15:00:00Z]

      assert {:ok, %{agenda: "Ata"}} =
               Meetings.update_meeting(head, meeting, attrs(%{"agenda" => "Ata"}), later)

      assert {:error, _} =
               Meetings.update_meeting(
                 head,
                 meeting,
                 attrs(%{"starts_at_local" => "2026-12-24T18:00"}),
                 later
               )
    end
  end

  test "próximas e anteriores, por setor; em andamento conta como próxima", %{captain: captain} do
    meeting_fixture(captain, %{"title" => "Depois", "starts_at_local" => "2026-12-24T18:00"})
    meeting_fixture(captain, %{"title" => "Antes"})

    meeting_fixture(captain, %{
      "title" => "Da mecânica",
      "sector_names" => ["Mecânica", "Gestão"],
      "starts_at_local" => "2026-12-25T18:00"
    })

    assert titles(Meetings.list_upcoming(nil, @now)) == ["Antes", "Depois", "Da mecânica"]
    assert titles(Meetings.list_upcoming("Software", @now)) == ["Antes", "Depois"]
    assert titles(Meetings.list_upcoming("Gestão", @now)) == ["Da mecânica"]

    # 18:59 e 19:00 de Brasília: a reunião das 18h dura 1h
    assert "Antes" in titles(Meetings.list_upcoming(nil, ~U[2026-12-23 21:59:00Z]))
    assert titles(Meetings.list_past(nil, ~U[2026-12-23 22:00:00Z])) == ["Antes"]
  end

  describe "falta em uma reunião marcada" do
    @next_day ~U[2026-12-24 15:00:00Z]

    defp justify(user, meeting, now \\ @next_day) do
      Absences.create_justification(
        user,
        %{"meeting_id" => to_string(meeting.id), "reason" => "Estava em prova."},
        now
      )
    end

    test "a data vem da reunião, no dia de Brasília", ctx do
      # 23:30 de Brasília já é o dia seguinte em UTC
      meeting = meeting_fixture(ctx.head, %{"starts_at_local" => "2026-12-23T23:30"})

      assert {:ok, justification} = justify(ctx.member, meeting)
      assert justification.meeting_id == meeting.id
      assert justification.meeting_date == ~D[2026-12-23]
    end

    test "recusa setor não convidado, dia futuro e repetição", ctx do
      meeting = meeting_fixture(ctx.head, %{"starts_at_local" => "2026-12-24T18:00"})

      assert {:error, changeset} = justify(ctx.outsider, meeting)
      assert "não está disponível" in errors_on(changeset).meeting_id
      assert {:error, _} = justify(ctx.member, meeting, @now)

      assert {:ok, _} = justify(ctx.member, meeting)
      assert {:error, changeset} = justify(ctx.member, meeting)
      assert errors_on(changeset).meeting_id == ["você já justificou a falta nesta reunião"]
    end

    test "cancelar a reunião mantém a justificativa", ctx do
      meeting = meeting_fixture(ctx.head)
      {:ok, _} = justify(ctx.member, meeting)
      {:ok, _} = Meetings.delete_meeting(ctx.head, meeting)

      assert [%{meeting: nil, meeting_date: ~D[2026-12-23]}] =
               Absences.list_justifications(ctx.member)
    end
  end
end

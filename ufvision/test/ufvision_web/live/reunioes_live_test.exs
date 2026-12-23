defmodule UfvisionWeb.ReunioesLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.{Clock, Meetings}

  setup do
    %{
      captain: user_fixture(%{role: :captain, sector: "Capitania"}),
      head: user_fixture(%{role: :sector_head, sector: "Software"}),
      member: user_fixture(%{sector: "Software"}),
      outsider: user_fixture(%{sector: "Mecânica"})
    }
  end

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  defp local(days),
    do: "#{Date.add(Clock.today(), days)}T18:00"

  # o formulário manda a data e a hora em campos separados
  defp campos(days), do: %{data: String.slice(local(days), 0, 10), hora: "18:00"}

  defp br(date), do: Calendar.strftime(date, "%d/%m/%Y")

  defp meeting_fixture(actor, attrs \\ %{}, now \\ DateTime.utc_now()) do
    {:ok, meeting} =
      Meetings.create_meeting(
        actor,
        Map.merge(
          %{
            "title" => "Alinhamento",
            "starts_at_local" => local(2),
            "sector_names" => ["Software"]
          },
          attrs
        ),
        now
      )

    meeting
  end

  test "exige login", %{conn: conn} do
    for path <- [~p"/reunioes", ~p"/reunioes/nova", ~p"/reunioes/1"] do
      assert {:error, {:redirect, %{to: "/sessions/new"}}} = live(conn, path)
    end
  end

  test "chefe marca uma reunião geral, e quem está com a página aberta vê", ctx do
    {:ok, other, _} = build_conn() |> login(ctx.outsider) |> live(~p"/reunioes")
    {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/reunioes/nova")

    # o próprio setor já vem marcado
    assert has_element?(view, "#form-reuniao input[value=Software][checked]")
    refute has_element?(view, "#form-reuniao input[value='Gestão'][checked]")

    view
    |> form("#form-reuniao", reuniao: %{title: "Reunião de janeiro", starts_at_local: campos(3)})
    |> render_change()

    view |> element("button", "Convidar todos") |> render_click()
    # marcar todos não apaga o que já foi digitado
    assert has_element?(view, "#form-reuniao input[value='Reunião de janeiro']")

    html = view |> form("#form-reuniao") |> render_submit()
    assert html =~ "Reunião marcada."
    assert has_element?(view, "#proximas .tag", "Geral")
    assert render(other) =~ "Reunião de janeiro"
  end

  test "mostra os erros do formulário", ctx do
    {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/reunioes/nova")

    html =
      view
      |> form("#form-reuniao",
        reuniao: %{title: "Ontem", starts_at_local: campos(-1), sector_names: [""]}
      )
      |> render_submit()

    assert html =~ "Início: já passou"
    assert html =~ "Setores: escolha pelo menos um setor"
  end

  test "membro vê, mas não marca, edita nem cancela", ctx do
    meeting =
      meeting_fixture(ctx.head, %{
        "agenda" => "Rever o <b>cronograma</b>",
        "notes" => "A Ana participa de casa",
        "online" => "true",
        "location" => "Sala 3",
        "link" => "https://meet.google.com/abc"
      })

    conn = login(ctx.conn, ctx.member)
    {:ok, view, _} = live(conn, ~p"/reunioes/#{meeting}")

    assert render(view) =~ "Rever o &lt;b&gt;cronograma"
    assert render(view) =~ "A Ana participa de casa"
    assert has_element?(view, "#proximas", "Sala 3 · Online")
    assert has_element?(view, ~s(a[href="https://meet.google.com/abc"]))
    refute has_element?(view, "#form-reuniao")
    refute has_element?(view, "a", "Marcar reunião")
    assert render_hook(view, "delete", %{}) =~ "sem permissão"
    assert Meetings.get_meeting(meeting.id)

    assert {:ok, _view, html} = conn |> live(~p"/reunioes/nova") |> follow_redirect(conn)
    assert html =~ "sem permissão"

    params = %{
      "title" => "Forjada",
      "starts_at_local" => local(1),
      "sector_names" => ["Software"]
    }

    {:ok, view, _} = live(conn, ~p"/reunioes/#{meeting}")
    assert render_hook(view, "save", %{"reuniao" => params}) =~ "sem permissão"
    assert Meetings.get_meeting(meeting.id).title == "Alinhamento"
  end

  test "o formulário mostra o local e o link conforme o formato", ctx do
    {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/reunioes/nova")
    assert has_element?(view, "#reuniao_location")
    refute has_element?(view, "#reuniao_link")

    change = &(view |> form("#form-reuniao", reuniao: &1) |> render_change())
    change.(%{online: true})
    assert has_element?(view, "#reuniao_location")
    assert has_element?(view, "#reuniao_link")

    change.(%{in_person: false})
    refute has_element?(view, "#reuniao_location")

    html = view |> form("#form-reuniao", reuniao: %{online: false}) |> render_submit()
    assert html =~ "Formato: marque presencial, online ou os dois"
  end

  test "quem marcou edita e cancela", ctx do
    meeting = meeting_fixture(ctx.head)
    conn = login(ctx.conn, ctx.head)

    {:ok, view, _} = live(conn, ~p"/reunioes/#{meeting}")
    html = view |> form("#form-reuniao", reuniao: %{title: "Outro nome"}) |> render_submit()
    assert html =~ "Outro nome"

    {:ok, view, _} = live(conn, ~p"/reunioes/#{meeting}")
    assert view |> element("button", "Cancelar reunião") |> render_click() =~ "Reunião cancelada."
    assert Meetings.get_meeting(meeting.id) == nil
  end

  test "marca uma reunião toda semana, e a lista mostra só a próxima", ctx do
    {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/reunioes/nova")
    refute has_element?(view, "#reuniao_repeat_until")

    change = &(view |> form("#form-reuniao", reuniao: &1) |> render_change())
    change.(%{title: "Semanal", starts_at_local: campos(3), repeats: "weekly"})
    refute has_element?(view, "#reuniao-repeticao")

    # daqui a 3, 10 e 17 dias; a seguinte seria no 24º
    last = Date.add(Clock.today(), 17)
    change.(%{repeat_until: br(Date.add(last, 6))})
    assert has_element?(view, "#reuniao-repeticao", "3 reuniões: tod")
    assert has_element?(view, "#reuniao-repeticao", "A última é em #{br(last)}")

    assert view |> form("#form-reuniao") |> render_submit() =~ "Reunião marcada."
    assert [_, _, _] = Meetings.list_upcoming()
    assert has_element?(view, "#proximas li:only-child", "Toda semana, até #{br(last)}")
  end

  test "edita e cancela só uma ou também as próximas", ctx do
    until = Date.to_iso8601(Date.add(Clock.today(), 23))
    meeting_fixture(ctx.head, %{"repeats" => "weekly", "repeat_until" => until})
    [first, second, third, fourth] = Meetings.list_upcoming()
    conn = login(ctx.conn, ctx.head)
    titles = fn -> Enum.map(Meetings.list_upcoming(), & &1.title) end

    save = fn meeting, params ->
      {:ok, view, _} = live(conn, ~p"/reunioes/#{meeting}")
      view |> form("#form-reuniao", reuniao: params) |> render_submit()
    end

    save.(second, %{title: "Só a segunda"})
    save.(third, %{title: "Da terceira em diante", apply_to: "following"})

    assert titles.() ==
             ["Alinhamento", "Só a segunda", "Da terceira em diante", "Da terceira em diante"]

    {:ok, view, _} = live(conn, ~p"/reunioes/#{first}")
    view |> element("button", "Cancelar só esta") |> render_click()
    assert length(titles.()) == 3

    {:ok, view, _} = live(conn, ~p"/reunioes/#{third}")
    html = view |> element("button", "Cancelar esta e as próximas") |> render_click()
    assert html =~ "Reuniões canceladas."
    assert titles.() == ["Só a segunda"]
    refute Meetings.get_meeting(fourth.id)
  end

  test "a página de faltas oferece a reunião do setor", ctx do
    long_ago = DateTime.add(DateTime.utc_now(), -5, :day)
    meeting = meeting_fixture(ctx.head, %{"starts_at_local" => local(-1)}, long_ago)
    conn = login(ctx.conn, ctx.member)

    assert conn |> get(~p"/faltas") |> html_response(200) =~ "Alinhamento"

    refute build_conn() |> login(ctx.outsider) |> get(~p"/faltas") |> html_response(200) =~
             "Alinhamento"

    conn =
      post(conn, ~p"/faltas",
        justification: %{meeting_id: meeting.id, meeting_date: "", reason: "Estava em prova."}
      )

    assert redirected_to(conn) == ~p"/faltas"
  end
end

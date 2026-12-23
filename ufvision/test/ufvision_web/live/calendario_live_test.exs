defmodule UfvisionWeb.CalendarioLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.{Clock, Meetings, Tasks}

  # Março de 2027 começa numa segunda e termina numa quarta.
  @march "/calendario?ver=mes&dia=2027-03-17&setor=todos"
  @week "/calendario?ver=semana&dia=2027-03-17&setor=todos"

  setup %{conn: conn} do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})

    %{
      captain: captain,
      member: user_fixture(%{name: "Ana Membro", sector: "Software"}),
      visitor: conn,
      conn: login(conn, captain)
    }
  end

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  # `today` fixo: o formulário recusa datas passadas ou longe demais
  defp task(actor, title, due_on, attrs \\ %{}) do
    attrs = Map.merge(%{"title" => title, "due_on" => due_on, "sector" => "Software"}, attrs)
    {:ok, task} = Tasks.create_task(actor, attrs, Date.from_iso8601!(due_on))
    task
  end

  defp meeting(actor, title, starts_at, sectors \\ ["Software"]) do
    attrs = %{
      "title" => title,
      "starts_at_local" => starts_at,
      "duration_minutes" => "90",
      "sector_names" => sectors,
      "location" => "Sala 3"
    }

    {:ok, meeting} = Meetings.create_meeting(actor, attrs, ~U[2027-03-01 03:00:00Z])
    meeting
  end

  test "o mês vai de domingo a sábado e mostra cada item no dia dele", ctx do
    task = task(ctx.captain, "Entregar relatório", "2027-03-31")
    # 23h30 em Brasília já é dia 6 em UTC
    meeting = meeting(ctx.captain, "Alinhamento", "2027-03-05T23:30")

    {:ok, view, _} = live(ctx.conn, @march)

    assert has_element?(view, "#periodo", "Março de 2027")
    assert has_element?(view, "tbody tr:first-child td:first-child#dia-2027-02-28.fora")
    assert has_element?(view, "tbody tr:nth-child(5) td:last-child#dia-2027-04-03.fora")
    refute has_element?(view, "tbody tr:nth-child(6)")

    assert has_element?(
             view,
             "#dia-2027-03-31 a[href^='/tarefas/#{task.id}?']",
             "Entregar relatório"
           )

    assert has_element?(view, "#dia-2027-03-05 a[href^='/reunioes/#{meeting.id}?']", "23:30")
    refute has_element?(view, "#dia-2027-03-06 .evento")
  end

  test "dia cheio mostra três e leva ao resto", ctx do
    for n <- 1..5, do: task(ctx.captain, "Peça #{n}", "2027-03-10")
    {:ok, view, _} = live(ctx.conn, @march)

    assert has_element?(view, "#dia-2027-03-10 .evento", "Peça 3")
    refute has_element?(view, "#dia-2027-03-10 .evento", "Peça 4")
    assert has_element?(view, "#dia-2027-03-10 a[aria-label='10 de março: 5 itens']")

    view |> element("#dia-2027-03-10 .calendario__mais", "mais 2") |> render_click()
    assert has_element?(view, "#periodo", "Quarta-feira, 10 de março de 2027")
    assert has_element?(view, ".calendario-dia .evento", "Peça 5")
  end

  test "a semana mostra horário, local e responsável; as setas andam uma semana", ctx do
    meeting(ctx.captain, "Alinhamento", "2027-03-20T18:00")
    task(ctx.captain, "Calibrar", "2027-03-14", %{"assignee_id" => ctx.member.id})
    task(ctx.captain, "Fora da semana", "2027-03-21")

    {:ok, view, _} = live(ctx.conn, @week)
    assert has_element?(view, "#periodo", "14 a 20 de março de 2027")
    assert has_element?(view, "#dia-2027-03-20 .evento", "18:00–19:30 · Sala 3")
    assert has_element?(view, "#dia-2027-03-14 .evento .avatar", "AM")
    refute render(view) =~ "Fora da semana"

    view |> element("a[aria-label='Próxima semana']") |> render_click()
    assert has_element?(view, "#periodo", "21 a 27 de março de 2027")
    assert has_element?(view, "#dia-2027-03-21 .evento", "Fora da semana")
  end

  test "na semana o período não aparece: o mês vai no 1º dia e onde ele vira", %{conn: conn} do
    months = fn html ->
      for day <- html |> LazyHTML.from_document() |> LazyHTML.query(".calendario-semana > li"),
          text = day |> LazyHTML.query(".calendario-semana__mes") |> LazyHTML.text(),
          text != "",
          do: {day |> LazyHTML.query("strong") |> LazyHTML.text(), String.trim(text)}
    end

    {:ok, view, html} = live(conn, @week)
    assert months.(html) == [{"14", "mar"}]
    assert has_element?(view, "#periodo.sr-only")

    {:ok, _, html} = live(conn, ~p"/calendario?ver=semana&dia=2027-03-02")
    assert months.(html) == [{"28", "fev"}, {"1", "mar"}]

    {:ok, _, html} = live(conn, ~p"/calendario?ver=semana&dia=2027-01-01")
    assert months.(html) == [{"27", "dez"}, {"1", "jan 2027"}]

    # no mês e no dia, o título continua
    for path <- [~p"/calendario?ver=mes&dia=2027-03-17", ~p"/calendario?ver=dia&dia=2027-03-17"] do
      {:ok, view, _} = live(conn, path)
      assert has_element?(view, "#periodo:not(.sr-only)")
    end
  end

  test "os botões são sempre os mesmos, e trocar a visão mantém o dia", %{conn: conn} do
    buttons = "nav[aria-label='Visualização'] a"

    labels = fn view ->
      for link <- view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query(buttons),
          do: link |> LazyHTML.text() |> String.trim()
    end

    # sem data no endereço, abre no dia de hoje
    {:ok, view, _} = live(conn, ~p"/calendario?ver=dia")
    assert has_element?(view, ".calendario-dia#dia-#{Clock.today()}")
    assert labels.(view) == ["Mês", "Semana", "Dia"]

    {:ok, view, _} = live(conn, @week)
    assert labels.(view) == ["Mês", "Semana", "Dia"]
    view |> element(buttons, "Dia") |> render_click()
    assert has_element?(view, ".calendario-dia#dia-2027-03-17")
    assert has_element?(view, buttons <> "[aria-current]", "Dia")
  end

  test "o título da semana que vira o mês ou o ano diz os dois", %{conn: conn} do
    {:ok, _, html} = live(conn, ~p"/calendario?ver=semana&dia=2027-03-02")
    assert html =~ "28 de fevereiro a 6 de março de 2027"

    {:ok, _, html} = live(conn, ~p"/calendario?ver=semana&dia=2027-01-01")
    assert html =~ "27 de dezembro de 2026 a 2 de janeiro de 2027"
  end

  test "de 31 de março, o mês anterior é fevereiro, e o filtro não se perde", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/calendario?ver=mes&dia=2027-03-31&setor=Hardware")
    view |> element("a[aria-label='Mês anterior']") |> render_click()

    assert has_element?(view, "#periodo", "Fevereiro de 2027")
    assert has_element?(view, ".setores-filtro a[aria-current]", "Hardware")

    # e trocar o setor não volta para o mês atual
    view |> element(".setores-filtro a", "Software") |> render_click()
    assert has_element?(view, "#periodo", "Fevereiro de 2027")
  end

  test "o membro começa no próprio setor e pode ver os outros", ctx do
    task(ctx.captain, "Do software", "2027-03-10")
    task(ctx.captain, "Da mecânica", "2027-03-10", %{"sector" => "Mecânica"})
    meeting(ctx.captain, "Só mecânica", "2027-03-11T18:00", ["Mecânica"])
    conn = login(ctx.visitor, ctx.member)

    {:ok, _, html} = live(conn, ~p"/calendario?ver=mes&dia=2027-03-17")
    assert html =~ "Do software"
    refute html =~ "Da mecânica"
    refute html =~ "Só mecânica"

    {:ok, _, html} = live(conn, @march)
    assert html =~ "Da mecânica"
    assert html =~ "Só mecânica"
  end

  test "a legenda mostra a cor de cada setor", ctx do
    {:ok, view, _} = ctx.conn |> login(ctx.member) |> live(~p"/calendario")

    for {sector, color} <- [{"Software", "#2f6fb0"}, {"Mecânica", "#b5482a"}] do
      assert has_element?(view, ~s(.calendario__legenda li[style*="#{color}"]), sector)
    end
  end

  test "prazo vencido aparece atrasado, e o entregue não", ctx do
    late = task(ctx.captain, "Esquecida", "2025-03-10")
    done = task(ctx.captain, "Entregue", "2025-03-10")
    {:ok, _} = Tasks.move_task(ctx.captain, done.id, :done)

    {:ok, view, _} = live(ctx.conn, ~p"/calendario?ver=dia&dia=2025-03-10")
    assert has_element?(view, ".evento--atrasada[href^='/tarefas/#{late.id}?']", "Atrasada")
    assert has_element?(view, ".evento--feita[href^='/tarefas/#{done.id}?']", "Entregue")
    refute has_element?(view, ".evento--atrasada[href^='/tarefas/#{done.id}?']")
  end

  test "o que alguém cria aparece no calendário aberto", ctx do
    {:ok, view, _} = live(ctx.conn, @march)
    task(ctx.member, "Tarefa nova", "2027-03-09")
    assert has_element?(view, "#dia-2027-03-09 .evento", "Tarefa nova")
    meeting(ctx.captain, "Reunião nova", "2027-03-09T10:00")
    assert has_element?(view, "#dia-2027-03-09 .evento", "Reunião nova")
  end

  test "endereço estranho cai no mês de hoje", %{conn: conn} do
    today = Clock.today()

    for query <- ["", "?ver=ano&dia=ontem", "?dia=2027-02-30", "?dia=9999-12-31", "?dia[]=1"] do
      {:ok, view, _} = live(conn, "/calendario" <> query)
      assert has_element?(view, ".calendario-mes #dia-#{today}.hoje"), query
    end
  end
end

defmodule UfvisionWeb.DesempenhoLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.Tasks
  alias UfvisionWeb.DesempenhoLive

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  setup do
    %{
      head: user_fixture(%{name: "Cap Soft", role: :sector_head, sector: "Software"}),
      member: user_fixture(%{name: "Ana Membro", role: :member, sector: "Software"})
    }
  end

  test "a entrega aparece na hora no gráfico aberto", %{conn: conn, member: member} do
    {:ok, view, html} = conn |> login(member) |> live(~p"/desempenho")
    assert html =~ "Nada neste período ainda."

    {:ok, task} = Tasks.create_task(member, %{"title" => "Voo", "assignee_id" => member.id})
    {:ok, _} = Tasks.move_task(member, task.id, :done)
    assert has_element?(view, "#grafico-tarefas .grafico__dica", "1 tarefa")
  end

  test "o membro vê a equipe, mas não outra pessoa nem horas por setor", ctx do
    conn = login(ctx.conn, ctx.member)
    {:ok, view, _} = live(conn, ~p"/desempenho?ver=equipe&periodo=semana")
    assert has_element?(view, "#grafico-setores-tarefas")
    refute has_element?(view, "#grafico-setores-horas")
    refute has_element?(view, "#btn-pessoa")
    assert view |> render() |> String.split("grafico__coluna\"") |> length() == 2 * 7 + 1

    {:ok, view, _} = live(conn, ~p"/desempenho?ver=#{ctx.head.id}&periodo=x")
    assert has_element?(view, ".filtros [aria-current]", "Eu")
    assert has_element?(view, ".filtros [aria-current]", "Semestre")
  end

  test "o capitão de setor escolhe só gente do próprio setor", ctx do
    other = user_fixture(%{name: "Davi Mecânica", role: :member, sector: "Mecânica"})
    conn = login(ctx.conn, ctx.head)
    {:ok, view, _} = live(conn, ~p"/desempenho?ver=equipe")
    assert has_element?(view, "#radar-setores")
    refute has_element?(view, "#grafico-setores-horas")
    refute has_element?(view, "#pessoas")

    view |> element("#btn-pessoa") |> render_click()
    refute has_element?(view, "#pessoas a", "Davi Mecânica")

    view |> element("#pessoas a", "Ana Membro") |> render_click()
    assert_patch(view, ~p"/desempenho?periodo=semestre&ver=#{ctx.member.id}")
    refute has_element?(view, "#pessoas")
    assert has_element?(view, "#btn-pessoa", "Ana Membro")
    assert has_element?(view, "#radar-perfil .grafico__legenda", "Ana Membro")

    # trocar o id no endereço não adianta
    {:ok, view, _} = live(conn, ~p"/desempenho?ver=#{other.id}")
    assert has_element?(view, ".filtros [aria-current]", "Eu")
  end

  test "o capitão geral vê qualquer pessoa e as horas de cada setor", ctx do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})
    {:ok, view, _} = ctx.conn |> login(captain) |> live(~p"/desempenho?ver=equipe")
    assert has_element?(view, "#grafico-setores-horas")
    assert has_element?(view, "#radar-setores .grafico__legenda", "Horas na sede")

    view |> element("#btn-pessoa") |> render_click()
    assert has_element?(view, "#pessoas a", "Capitão Software")
    assert has_element?(view, "#pessoas a", "Membro · Software")
  end

  test "a foto aparece na escolha e no topo; quem não tem fica com as iniciais", ctx do
    captain = user_fixture(%{name: "Bia Capitã", role: :captain, sector: "Capitania"})
    ctx.member |> Ecto.Changeset.change(photo_version: "abc") |> Ufvision.Repo.update!()
    photo = "img[src='/membros/#{ctx.member.id}/foto?v=abc']"

    {:ok, view, _} = ctx.conn |> login(captain) |> live(~p"/desempenho")
    assert has_element?(view, ".desempenho__quem", "BC")

    view |> element("#btn-pessoa") |> render_click()
    assert has_element?(view, "#pessoas a[href*='ver=#{ctx.member.id}'] #{photo}")
    assert has_element?(view, "#pessoas a[href*='ver=#{ctx.head.id}'] .avatar", "CS")

    view |> element("#pessoas a", "Ana Membro") |> render_click()
    assert has_element?(view, ".desempenho__quem #{photo}")

    # os números são de todos: não há uma pessoa para mostrar
    {:ok, view, _} = ctx.conn |> login(captain) |> live(~p"/desempenho?ver=equipe")
    refute has_element?(view, ".desempenho__quem")
  end

  test "a pessoa sai do setor com o gráfico dela aberto: volta para o próprio", ctx do
    {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/desempenho?ver=#{ctx.member.id}")
    ctx.member |> Ecto.Changeset.change(sector: "Hardware") |> Ufvision.Repo.update!()

    send(view.pid, :tasks_changed)
    assert has_element?(view, "#radar-perfil .grafico__legenda", "Você")
  end

  test "o radar compara a pessoa com a média da equipe", ctx do
    for title <- ["Voo", "Pouso"] do
      attrs = %{"title" => title, "assignee_id" => ctx.member.id}
      {:ok, task} = Tasks.create_task(ctx.member, attrs)
      {:ok, _} = Tasks.move_task(ctx.member, task.id, :done)
    end

    {:ok, view, _} = ctx.conn |> login(ctx.member) |> live(~p"/desempenho")
    # duas pessoas, duas entregas de uma só: o dobro da média, na borda de cima
    assert has_element?(view, "#radar-perfil svg[aria-label*='Tarefas entregues: 2, média 1,0']")
    assert has_element?(view, "#radar-perfil .radar__serie circle[cx='210.0'][cy='90.0']")
    # sem prazo nas tarefas, esse eixo não aparece
    refute has_element?(view, "#radar-perfil .radar__eixo", "No prazo")
  end

  test "cada período abre, com ou sem dados", %{conn: conn, member: member} do
    conn = login(conn, member)

    for {param, unit} <- [
          {"semana", "dia"},
          {"mes", "dia"},
          {"semestre", "semana"},
          {"ano", "mês"},
          {"tudo", "mês"}
        ] do
      {:ok, view, _} = live(conn, ~p"/desempenho?periodo=#{param}")
      assert has_element?(view, "#grafico-tarefas h2", "Tarefas entregues por #{unit}")
    end
  end

  test "a linha para em hoje, sem fingir zero nos dias que não chegaram", ctx do
    {:ok, task} =
      Tasks.create_task(ctx.member, %{"title" => "Voo", "assignee_id" => ctx.member.id})

    {:ok, _} = Tasks.move_task(ctx.member, task.id, :done)
    {:ok, view, _} = ctx.conn |> login(ctx.member) |> live(~p"/desempenho?periodo=mes")

    points = view |> element("#grafico-tarefas") |> render() |> String.split("grafico__ponto")
    assert length(points) - 1 == Ufvision.Clock.today().day
  end

  test "o eixo usa números redondos que cobrem o maior valor" do
    assert DesempenhoLive.ticks(0) == [0, 1]
    assert DesempenhoLive.ticks(3) == [0, 1, 2, 3]
    assert DesempenhoLive.ticks(7.5) == [0, 2, 4, 6, 8]
    assert DesempenhoLive.ticks(130) == [0, 50, 100, 150]
  end
end

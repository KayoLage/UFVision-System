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
    refute has_element?(view, "#form-pessoa")
    assert view |> render() |> String.split("grafico__coluna\"") |> length() == 2 * 7 + 1

    {:ok, view, _} = live(conn, ~p"/desempenho?ver=#{ctx.head.id}&periodo=x")
    assert has_element?(view, ".filtros [aria-current]", "Eu")
    assert has_element?(view, ".filtros [aria-current]", "Semestre")
  end

  test "o capitão escolhe uma pessoa", ctx do
    {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/desempenho?ver=equipe")
    assert has_element?(view, "#grafico-setores-horas")

    view |> form("#form-pessoa", ver: ctx.member.id) |> render_change()
    assert_patch(view, ~p"/desempenho?periodo=semestre&ver=#{ctx.member.id}")
    assert has_element?(view, "#ver option[selected]", "Ana Membro")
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

  test "o eixo usa números redondos que cobrem o maior valor" do
    assert DesempenhoLive.ticks(0) == [0, 1]
    assert DesempenhoLive.ticks(3) == [0, 1, 2, 3]
    assert DesempenhoLive.ticks(7.5) == [0, 2, 4, 6, 8]
    assert DesempenhoLive.ticks(130) == [0, 50, 100, 150]
  end
end

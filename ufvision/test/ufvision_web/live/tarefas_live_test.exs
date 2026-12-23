defmodule UfvisionWeb.TarefasLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.{Accounts, Clock, Tasks}

  setup do
    %{
      captain: user_fixture(%{role: :captain, sector: "Capitania"}),
      head: user_fixture(%{role: :sector_head, sector: "Software"}),
      member: user_fixture(%{name: "Ana Souza", sector: "Software"}),
      outsider: user_fixture(%{sector: "Mecânica"})
    }
  end

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  defp task_fixture(actor, title) do
    {:ok, task} = Tasks.create_task(actor, %{"title" => title})
    task
  end

  describe "acesso" do
    test "exige login", %{conn: conn} do
      for path <- [~p"/tarefas", ~p"/tarefas/nova", ~p"/tarefas/1"] do
        assert {:error, {:redirect, %{to: "/sessions/new"}}} = live(conn, path)
      end
    end

    test "senha provisória não entra", %{conn: conn, head: head, member: member} do
      {:ok, _, temp} = Accounts.reset_password_by(head, member)
      conn = post(conn, ~p"/sessions", session: %{email: member.email, password: temp})

      assert {:error, {:redirect, %{to: "/conta/senha"}}} = live(conn, ~p"/tarefas")
    end

    # O WebSocket não passa pelos plugs: a tranca precisa valer sozinha.
    test "on_mount barra a conexão sem login, vencida e com senha provisória", ctx do
      valid = build_conn() |> login(ctx.outsider) |> get_session()
      {:ok, reset, temp} = Accounts.reset_password_by(ctx.head, ctx.member)

      provisional =
        build_conn()
        |> post(~p"/sessions", session: %{email: reset.email, password: temp})
        |> get_session()

      for {session, to} <- [
            {%{}, "/sessions/new"},
            {%{"user_id" => ctx.outsider.id}, "/sessions/new"},
            {%{valid | "user_id" => 0}, "/sessions/new"},
            {%{valid | "logged_in_at" => valid["logged_in_at"] - 12 * 3600}, "/sessions/new"},
            {provisional, "/conta/senha"}
          ] do
        assert {:halt, %{redirected: {:redirect, %{to: ^to}}}} =
                 UfvisionWeb.Auth.on_mount(
                   :require_team_member,
                   %{},
                   session,
                   %Phoenix.LiveView.Socket{}
                 )
      end
    end

    test "a tela aberta se fecha quando a sessão chega às 12 horas", ctx do
      session = build_conn() |> login(ctx.member) |> get_session()
      almost = %{session | "logged_in_at" => session["logged_in_at"] - 12 * 3600 + 1}

      {:ok, view, _html} = build_conn() |> init_test_session(almost) |> live(~p"/tarefas")
      assert_redirect(view, "/sessions/new", 2_500)
    end

    test "sair derruba a tela aberta", %{conn: conn, member: member} do
      UfvisionWeb.Endpoint.subscribe("users_sessions:#{member.id}")
      conn |> login(member) |> delete(~p"/sessions/#{member.id}")
      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect"}
    end
  end

  describe "quadro" do
    test "um card por setor: o próprio começa aberto, e os outros abrem e fecham", ctx do
      task_fixture(ctx.member, "Tarefa de software")
      task_fixture(ctx.outsider, "Tarefa de mecânica")
      {:ok, view, html} = ctx.conn |> login(ctx.member) |> live(~p"/tarefas")

      assert html =~ "Tarefa de software"
      refute html =~ "Tarefa de mecânica"
      # fechado, o card ainda resume o setor
      assert has_element?(view, "#setor-Mecanica [aria-expanded=false]", "0 de 1 concluídas")

      toggle = element(view, "#setor-Mecanica button[aria-expanded]")
      assert render_click(toggle) =~ "Tarefa de mecânica"
      refute render_click(toggle) =~ "Tarefa de mecânica"

      assert view |> element("#abrir-todos") |> render_click() =~ "Tarefa de mecânica"
      refute view |> element("#abrir-todos") |> render_click() =~ "Tarefa de software"
      assert render_hook(view, "toggle", %{"sector" => "inventado"})
    end

    test "o filtro mostra só um setor", ctx do
      task_fixture(ctx.member, "Tarefa de software")
      {:ok, view, _} = ctx.conn |> login(ctx.outsider) |> live(~p"/tarefas?setor=Software")

      assert has_element?(view, "#setor-Software", "Tarefa de software")
      refute has_element?(view, "#setor-Mecanica")
    end

    test "o resumo conta por andamento e avisa das atrasadas", ctx do
      task = task_fixture(ctx.member, "Pronta")
      {:ok, _} = Tasks.move_task(ctx.member, task.id, :done)
      old = %{"title" => "Velha", "due_on" => "2020-01-31"}
      {:ok, _} = Tasks.create_task(ctx.member, old, ~D[2020-01-01])
      {:ok, view, _} = ctx.conn |> login(ctx.member) |> live(~p"/tarefas")

      for text <- ["1 a fazer", "0 em andamento", "1 atrasada", "1 de 2 concluídas"] do
        summary = view |> element("#setor-Software .setor-card__topo") |> render()
        assert summary |> LazyHTML.from_fragment() |> LazyHTML.text() =~ text
      end
    end

    test "o botão move, e quem está com o quadro aberto vê na hora", ctx do
      task = task_fixture(ctx.member, "Testar pouso")
      {:ok, view, _} = ctx.conn |> login(ctx.member) |> live(~p"/tarefas")
      {:ok, other, _} = build_conn() |> login(ctx.head) |> live(~p"/tarefas")

      view |> element("#tarefa-#{task.id} button[phx-value-status=doing]") |> render_click()

      assert has_element?(view, "#coluna-Software-doing #tarefa-#{task.id}")
      assert has_element?(other, "#coluna-Software-doing #tarefa-#{task.id}")
    end

    test "de outro setor: sem botões, e o evento forjado é recusado", ctx do
      task = task_fixture(ctx.member, "Testar pouso")
      {:ok, view, _} = ctx.conn |> login(ctx.outsider) |> live(~p"/tarefas?setor=Software")

      assert has_element?(view, "#tarefa-#{task.id}.tarefa--fixa")
      refute has_element?(view, "#tarefa-#{task.id} button")

      for id <- [to_string(task.id), "abc", "99999999999999999999"] do
        html = render_hook(view, "move", %{"id" => id, "status" => "done"})
        assert html =~ "Não foi possível mover a tarefa."
      end

      assert Tasks.get_task(task.id).status == :todo
    end
  end

  describe "janela da tarefa" do
    test "membro cria uma tarefa", ctx do
      {:ok, view, _} = ctx.conn |> login(ctx.member) |> live(~p"/tarefas/nova")

      html = view |> form("#form-tarefa", tarefa: %{title: "ab"}) |> render_submit()
      assert html =~ "Título: use pelo menos 3 caracteres"

      html =
        view
        |> form("#form-tarefa",
          tarefa: %{title: "Soldar ESC", assignee_id: ctx.member.id, due_on: "31/01/2020"}
        )
        |> render_submit()

      assert html =~ "Prazo: não pode ser antes de hoje"

      due_on = Clock.today() |> Date.add(5) |> Calendar.strftime("%d/%m/%Y")

      html =
        view
        |> form("#form-tarefa",
          tarefa: %{title: "Soldar ESC", assignee_id: ctx.member.id, due_on: due_on}
        )
        |> render_submit()

      assert html =~ "Tarefa criada."
      assert html =~ "Soldar ESC"
      assert html =~ due_on
      assert html =~ "AS"
      refute has_element?(view, "#modal-tarefa")
    end

    test "o capitão cria a partir do card de um setor, que fica aberto", ctx do
      {:ok, view, _} = ctx.conn |> login(ctx.captain) |> live(~p"/tarefas")
      view |> element("#setor-Hardware button[aria-expanded]") |> render_click()
      view |> element("#setor-Hardware a", "Nova tarefa") |> render_click()
      assert has_element?(view, "#form-tarefa option[selected]", "Hardware")

      view |> form("#form-tarefa", tarefa: %{title: "Soldar ESC"}) |> render_submit()
      assert has_element?(view, "#coluna-Hardware-todo", "Soldar ESC")
    end

    test "editar não tira o responsável que mudou de setor", ctx do
      attrs = %{"title" => "Voo", "assignee_id" => ctx.member.id}
      {:ok, task} = Tasks.create_task(ctx.member, attrs)
      ctx.member |> Ecto.Changeset.change(sector: "Hardware") |> Ufvision.Repo.update!()

      {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/tarefas/#{task}")
      view |> form("#form-tarefa", tarefa: %{title: "Voo longo"}) |> render_submit()
      assert %{title: "Voo longo", assignee_id: id} = Tasks.get_task(task.id)
      assert id == ctx.member.id
    end

    test "o prazo é digitado e mostrado em dd/mm/aaaa", ctx do
      {:ok, view, _} = ctx.conn |> login(ctx.head) |> live(~p"/tarefas/nova")
      due_on = Date.add(Clock.today(), 40)
      typed = Calendar.strftime(due_on, "%d/%m/%Y")
      wrong = %{title: "Voo", due_on: "31/02/2027"}

      assert view |> form("#form-tarefa", tarefa: wrong) |> render_submit() =~
               "Prazo: valor inválido"

      assert has_element?(view, "#form-tarefa input[value='31/02/2027']")

      view |> form("#form-tarefa", tarefa: %{due_on: typed}) |> render_submit()
      assert [%{due_on: ^due_on} = task] = Tasks.list_tasks("Software")
      {:ok, view, _} = live(ctx.conn |> login(ctx.head), ~p"/tarefas/#{task}")
      assert has_element?(view, "#form-tarefa input[value='#{typed}']")
    end

    test "trocar o setor troca os possíveis responsáveis", ctx do
      {:ok, view, _} = ctx.conn |> login(ctx.captain) |> live(~p"/tarefas/nova?setor=Hardware")
      refute has_element?(view, "#form-tarefa option", "Ana Souza")

      view |> form("#form-tarefa", tarefa: %{sector: "Software"}) |> render_change()
      assert has_element?(view, "#form-tarefa option", "Ana Souza")
    end

    test "chefe edita e exclui; membro só lê", ctx do
      task = task_fixture(ctx.member, "Testar pouso")

      {:ok, view, _} = ctx.conn |> login(ctx.member) |> live(~p"/tarefas/#{task.id}")
      refute has_element?(view, "#form-tarefa")
      assert render_hook(view, "delete", %{}) =~ "sem permissão"
      assert Tasks.get_task(task.id)

      conn = login(build_conn(), ctx.head)
      {:ok, view, _} = live(conn, ~p"/tarefas/#{task.id}")

      html = view |> form("#form-tarefa", tarefa: %{title: "Testar voo"}) |> render_submit()
      assert html =~ "Testar voo"

      {:ok, view, _} = live(conn, ~p"/tarefas/#{task.id}")
      assert view |> element("button", "Excluir") |> render_click() =~ "Tarefa excluída."
      assert Tasks.get_task(task.id) == nil
    end

    test "id inexistente ou malformado volta para o quadro", ctx do
      conn = login(ctx.conn, ctx.member)

      for id <- ["0", "abc", "99999999999999999999"] do
        assert {:ok, _view, html} = conn |> live("/tarefas/#{id}") |> follow_redirect(conn)
        assert html =~ "Tarefa não encontrada."
      end
    end
  end
end

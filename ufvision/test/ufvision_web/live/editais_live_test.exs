defmodule UfvisionWeb.EditaisLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.{Clock, Recruitment, Repo}
  alias Ufvision.Recruitment.Notice

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  defp attrs(from, to) do
    %{
      title: "Processo Seletivo 2027",
      opens_on: Date.add(Clock.today(), from),
      closes_on: Date.add(Clock.today(), to),
      notice_url: "https://exemplo.com/edital.pdf",
      apply_url: "https://exemplo.com/inscricao"
    }
  end

  setup do
    %{captain: user_fixture(%{role: :captain, sector: "Capitania"})}
  end

  test "sem edital, a página pública avisa que não há processo aberto", %{conn: conn} do
    html = conn |> get(~p"/processo-seletivo") |> html_response(200)
    assert html =~ "Não temos processo seletivo aberto"
    refute html =~ "Gerenciar editais"
    refute conn |> get(~p"/") |> html_response(200) =~ "Processo seletivo aberto!"
  end

  test "no menu, a equipe vai para a página interna, e não para a pública", ctx do
    head = user_fixture(%{role: :sector_head, sector: "Software"})

    for {user, path} <- [
          {ctx.captain, "/processo-seletivo/editais"},
          {head, "/processo-seletivo/editais"},
          {user_fixture(), "/processo-seletivo/editais"},
          {user_fixture(%{role: :advisor, sector: nil}), "/processo-seletivo/editais"},
          {nil, "/processo-seletivo"}
        ] do
      conn = if user, do: login(build_conn(), user), else: build_conn()
      html = conn |> get(~p"/sobre") |> html_response(200)

      links =
        for link <- html |> LazyHTML.from_document() |> LazyHTML.query("#nav a"),
            LazyHTML.text(link) =~ "Processo Seletivo",
            do: link |> LazyHTML.attribute("href") |> hd()

      assert {user && user.role, links} == {user && user.role, [path]}
    end
  end

  test "o capitão publica, e o visitante vê o edital e o aviso na home", ctx do
    conn = login(ctx.conn, ctx.captain)
    assert conn |> get(~p"/processo-seletivo") |> html_response(200) =~ "Gerenciar editais"
    {:ok, view, _} = live(conn, ~p"/processo-seletivo/editais/novo")

    wrong = %{attrs(0, 10) | notice_url: "ftp://x"}

    assert view |> form("#form-edital", edital: wrong) |> render_submit() =~
             "Link do edital: deve"

    assert view |> form("#form-edital", edital: attrs(-10, -1)) |> render_submit() =~
             "Encerramento: não pode ser antes de hoje"

    assert view |> form("#form-edital", edital: attrs(0, 10)) |> render_submit() =~ "publicado"

    html = build_conn() |> get(~p"/processo-seletivo") |> html_response(200)
    assert html =~ "Inscrições abertas"
    assert html =~ ~s(href="https://exemplo.com/inscricao")
    assert build_conn() |> get(~p"/") |> html_response(200) =~ "Processo seletivo aberto!"

    [notice] = Recruitment.list_notices()
    {:ok, view, _} = live(conn, ~p"/processo-seletivo/editais/#{notice.id}")
    assert view |> element("#modal-edital button", "Excluir") |> render_click() =~ "excluído"
    assert Recruitment.list_notices() == []
  end

  test "o que ainda não abriu não aceita inscrição, e o encerrado vai para os anteriores", ctx do
    {:ok, notice} = Recruitment.save_notice(ctx.captain, %Notice{}, attrs(5, 10))
    html = ctx.conn |> get(~p"/processo-seletivo") |> html_response(200)
    assert html =~ "Em breve"
    refute html =~ "Fazer inscrição"

    # o tempo passou: hoje já é depois do último dia
    notice
    |> Ecto.Changeset.change(Map.take(attrs(-10, -1), [:opens_on, :closes_on]))
    |> Repo.update!()

    html = ctx.conn |> get(~p"/processo-seletivo") |> html_response(200)
    assert html =~ "Não temos processo seletivo aberto"
    assert html =~ "Editais anteriores"
  end

  test "o resto da equipe acompanha os editais, mas não gerencia", ctx do
    details = Map.put(attrs(0, 10), :description, "Quatro vagas em Software.")
    {:ok, notice} = Recruitment.save_notice(ctx.captain, %Notice{}, details)

    for attrs <- [%{}, %{role: :sector_head}, %{role: :advisor, sector: nil}] do
      conn = login(build_conn(), user_fixture(attrs))
      {:ok, view, _} = live(conn, ~p"/processo-seletivo/editais")

      assert has_element?(view, "#edital-#{notice.id} .tag", "Inscrições abertas")
      assert has_element?(view, "#edital-#{notice.id}", "Quatro vagas em Software.")
      assert has_element?(view, ~s(a[href="https://exemplo.com/edital.pdf"]), "Ler o edital")
      refute has_element?(view, "a", "Novo edital")
      refute has_element?(view, "a", "Editar")

      for path <- [~p"/processo-seletivo/editais/novo", ~p"/processo-seletivo/editais/#{notice}"] do
        assert {:ok, view, html} = conn |> live(path) |> follow_redirect(conn)
        assert html =~ "Só o Capitão Geral publica editais."
        refute has_element?(view, "#form-edital")
      end

      forged = %{"edital" => %{"title" => "Forjado"}}
      assert render_hook(view, "save", forged) =~ "Só o Capitão Geral publica editais."
      assert render_hook(view, "delete", %{}) =~ "Só o Capitão Geral publica editais."
      assert [%{title: "Processo Seletivo 2027"}] = Recruitment.list_notices()

      refute conn |> get(~p"/processo-seletivo") |> html_response(200) =~ "Gerenciar editais"
    end
  end
end

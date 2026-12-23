defmodule UfvisionWeb.AdvisorTest do
  @moduledoc "As telas da equipe vistas por um orientador."
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.Absences

  setup %{conn: conn} do
    advisor = user_fixture(%{name: "Prof. Lia", role: :advisor, sector: nil})
    %{visitor: conn, login: login(conn, advisor), conn: login(conn, advisor)}
  end

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  test "entra pelo calendário e não vê o ponto", %{conn: conn, login: login} do
    assert redirected_to(login) == ~p"/calendario"
    assert {:error, {:redirect, %{to: "/calendario"}}} = live(conn, ~p"/ponto")

    {:ok, view, _} = live(conn, ~p"/calendario")
    refute has_element?(view, "#nav a", "Bater ponto")
    assert has_element?(view, ".nav__usuario", "Orientador")
  end

  test "abre as páginas da equipe, sem os botões de alterar", %{conn: conn} do
    user_fixture(%{name: "Ana Membro"})

    for path <- [~p"/horas", ~p"/conta", ~p"/processo-seletivo"] do
      assert conn |> get(path) |> html_response(200)
    end

    assert conn |> get(~p"/horas") |> html_response(200) =~ "Ana Membro"

    {:ok, view, _} = live(conn, ~p"/tarefas")
    refute has_element?(view, "a", "Nova tarefa")
    {:ok, view, _} = live(conn, ~p"/reunioes")
    refute has_element?(view, "a", "Marcar reunião")

    for path <- [~p"/tarefas/nova", ~p"/reunioes/nova"] do
      assert {:ok, _view, html} = conn |> live(path) |> follow_redirect(conn)
      assert html =~ "sem permissão"
    end

    assert conn |> get(~p"/usuarios") |> redirected_to() == ~p"/calendario"
  end

  test "vê as faltas da equipe, mas não justifica", %{conn: conn} do
    {:ok, _} =
      Absences.create_justification(user_fixture(%{name: "Ana Membro"}), %{
        "meeting_date" => Date.to_iso8601(Ufvision.Clock.today()),
        "reason" => "Estava em prova."
      })

    html = conn |> get(~p"/faltas") |> html_response(200)
    assert html =~ "Estava em prova."
    refute html =~ "form-falta"

    params = %{meeting_date: Date.to_iso8601(Ufvision.Clock.today()), reason: "Estava em aula."}
    assert conn |> post(~p"/faltas", justification: params) |> redirected_to() == ~p"/faltas"
    assert length(Ufvision.Repo.all(Absences.Justification)) == 1
  end

  test "o desempenho começa na equipe e abre o de qualquer pessoa", %{conn: conn} do
    member = user_fixture(%{name: "Ana Membro"})

    {:ok, view, _} = live(conn, ~p"/desempenho")
    assert has_element?(view, ".filtros a[aria-current]", "Equipe toda")
    refute has_element?(view, ".filtros a", ~r/^\s*Eu\s*$/)

    {:ok, view, _} = live(conn, ~p"/desempenho?ver=#{member.id}")
    assert has_element?(view, ".desempenho__quem h2", "Ana Membro")
  end

  test "o capitão geral cadastra pela tela de membros", %{visitor: visitor} do
    conn = login(visitor, user_fixture(%{role: :captain, sector: "Capitania"}))
    params = %{name: "Prof. Rui", email: "rui@ufvision.test", sector: "Orientador"}

    assert conn |> post(~p"/usuarios", usuario: params) |> html_response(200) =~ "Conta criada"
    html = conn |> get(~p"/usuarios") |> html_response(200)
    assert html =~ "Prof. Rui"

    rui = Ufvision.Accounts.get_user_by(email: "rui@ufvision.test")
    assert {rui.role, rui.sector} == {:advisor, nil}

    html = conn |> get(~p"/usuarios/#{rui}/cargo") |> html_response(200)
    assert html =~ "Prof. Rui é Orientador."
    assert html =~ ~r/<option value="Orientador" selected/
  end
end

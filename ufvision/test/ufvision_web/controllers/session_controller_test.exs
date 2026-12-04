defmodule UfvisionWeb.SessionControllerTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  setup do
    %{user: user_fixture()}
  end

  # Atalho: simula um usuário já logado (grava user_id na sessão de teste).
  defp log_in(conn, user), do: init_test_session(conn, %{user_id: user.id})

  describe "GET /sessions/new" do
    test "mostra o formulário de login", %{conn: conn} do
      conn = get(conn, ~p"/sessions/new")
      html = html_response(conn, 200)
      assert html =~ "Área da equipe"
      assert html =~ ~s(name="session[email]")
    end

    test "quem já está logado vai direto para o ponto", %{conn: conn, user: user} do
      conn = conn |> log_in(user) |> get(~p"/sessions/new")
      assert redirected_to(conn) == ~p"/ponto"
    end
  end

  describe "POST /sessions (login)" do
    test "credenciais corretas criam a sessão", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/sessions",
          session: %{email: user.email, password: valid_user_password()}
        )

      assert redirected_to(conn) == ~p"/ponto"
      assert get_session(conn, :user_id) == user.id
    end

    test "senha errada mostra erro e NÃO cria sessão", %{conn: conn, user: user} do
      conn = post(conn, ~p"/sessions", session: %{email: user.email, password: "errada"})

      html = html_response(conn, 200)
      assert html =~ "E-mail ou senha incorretos."
      # o e-mail digitado é preservado no formulário
      assert html =~ ~s(value="#{user.email}")
      refute get_session(conn, :user_id)
    end

    test "e-mail inexistente dá a MESMA mensagem (não revela quem existe)", %{conn: conn} do
      conn = post(conn, ~p"/sessions", session: %{email: "x@ufvision.test", password: "123456"})
      assert html_response(conn, 200) =~ "E-mail ou senha incorretos."
    end

    test "formulário adulterado não causa erro 500", %{conn: conn} do
      conn = post(conn, ~p"/sessions", %{"session" => %{"email" => %{"a" => "b"}}})
      assert html_response(conn, 200) =~ "Informe e-mail e senha."
    end
  end

  describe "rota protegida /ponto" do
    test "sem login redireciona para o formulário de login", %{conn: conn} do
      conn = get(conn, ~p"/ponto")

      assert redirected_to(conn) == ~p"/sessions/new"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "login"
    end

    test "com login mostra a página", %{conn: conn, user: user} do
      conn = conn |> log_in(user) |> get(~p"/ponto")

      html = html_response(conn, 200)
      assert html =~ "Bater ponto"
      assert html =~ user.name
    end
  end

  describe "DELETE /sessions/:id (logout)" do
    test "encerra a sessão: depois disso /ponto volta a exigir login", %{conn: conn, user: user} do
      # login "de verdade" (cookie real), não o atalho de teste
      conn = post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
      assert html_response(get(conn, ~p"/ponto"), 200) =~ "Bater ponto"

      conn = delete(conn, ~p"/sessions/#{user.id}")
      assert redirected_to(conn) == ~p"/"

      conn = get(conn, ~p"/ponto")
      assert redirected_to(conn) == ~p"/sessions/new"
    end
  end

  describe "cabeçalho dinâmico" do
    test "visitante vê Entrar e não vê Sair", %{conn: conn} do
      html = conn |> get(~p"/") |> html_response(200)
      assert html =~ "nav__entrar"
      refute html =~ "nav__sair"
    end

    test "logado vê nome, cargo e Sair, e não vê Entrar", %{conn: conn, user: user} do
      html = conn |> log_in(user) |> get(~p"/") |> html_response(200)
      assert html =~ user.name
      assert html =~ "Membro"
      assert html =~ "nav__sair"
      refute html =~ "nav__entrar"
    end
  end
end

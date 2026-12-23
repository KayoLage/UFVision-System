defmodule UfvisionWeb.AccessControlTest do
  @moduledoc """
  Testes transversais de segurança: toda rota da área da equipe exige login,
  a sessão tem os atributos de cookie certos e nada sensível vaza nas páginas.
  """
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Clock, Recruitment}
  alias Ufvision.Recruitment.Notice

  describe "rotas da área da equipe exigem login" do
    for path <- ["/ponto", "/horas", "/faltas"] do
      test "GET #{path} sem login redireciona para o login", %{conn: conn} do
        conn = get(conn, unquote(path))
        assert redirected_to(conn) == "/sessions/new"
      end
    end

    for path <- ["/faltas"] do
      test "POST #{path} sem login é barrado", %{conn: conn} do
        conn = post(conn, unquote(path), %{})
        assert redirected_to(conn) == "/sessions/new"
      end
    end
  end

  describe "páginas públicas" do
    for path <- ["/", "/sobre", "/apoie", "/sessions/new"] do
      test "GET #{path} abre sem login", %{conn: conn} do
        assert html_response(get(conn, unquote(path)), 200)
      end
    end
  end

  describe "sessão e cabeçalhos" do
    test "o cookie de sessão é HttpOnly, SameSite=Lax e expira em 12h" do
      user = user_fixture()

      conn =
        post(build_conn(), ~p"/sessions",
          session: %{email: user.email, password: valid_user_password()}
        )

      cookies = conn |> get_resp_header("set-cookie") |> Enum.join("; ")

      assert cookies =~ ~r/httponly/i
      assert cookies =~ ~r/samesite=lax/i
      assert cookies =~ ~r/max-age=43200/i
    end

    test "respostas HTML trazem cabeçalhos de segurança do navegador", %{conn: conn} do
      conn = get(conn, ~p"/")

      assert get_resp_header(conn, "x-frame-options") == ["SAMEORIGIN"]
      assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    end

    test "o navegador só executa os scripts da própria página", %{conn: conn} do
      # com inscrições abertas, a home tem um segundo script embutido
      {:ok, _} =
        Recruitment.save_notice(user_fixture(%{role: :captain}), %Notice{}, %{
          title: "Processo Seletivo",
          opens_on: Clock.today(),
          closes_on: Clock.today(),
          notice_url: "https://exemplo.com/edital.pdf"
        })

      [first, second] =
        for _ <- 1..2 do
          conn = get(conn, ~p"/")
          [policy] = get_resp_header(conn, "content-security-policy")
          [_, nonce] = Regex.run(~r/script-src 'self' 'nonce-([^']+)'(?:;|$)/, policy)

          inline =
            conn
            |> html_response(200)
            |> LazyHTML.from_document()
            |> LazyHTML.query("script:not([src])")
            |> LazyHTML.attribute("nonce")

          assert inline == [nonce, nonce]
          nonce
        end

      assert first != second
    end
  end

  describe "vazamento de dados" do
    test "o hash de senha nunca aparece nas páginas" do
      captain = user_fixture(%{role: :captain})
      _other = user_fixture(%{role: :member})

      conn =
        post(build_conn(), ~p"/sessions",
          session: %{email: captain.email, password: valid_user_password()}
        )

      for path <- [~p"/horas", ~p"/faltas", ~p"/ponto"] do
        html = conn |> get(path) |> html_response(200)
        refute html =~ "pbkdf2"
        refute html =~ "password_hash"
      end
    end
  end
end

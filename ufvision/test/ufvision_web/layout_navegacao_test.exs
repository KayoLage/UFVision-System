defmodule UfvisionWeb.LayoutNavegacaoTest do
  @moduledoc """
  Na área da equipe o layout não oferece atalhos para as páginas públicas:
  o membro só sai dela clicando em "Sair".
  """
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  defp rodape(html) do
    [rodape] = Regex.run(~r{<footer.*?</footer>}s, html)
    rodape
  end

  test "visitante vê os links públicos no rodapé e o logo leva ao início", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)

    assert rodape(html) =~ ~s(href="/sobre")
    assert rodape(html) =~ ~s(href="/apoie")
    assert html =~ ~r{<a [^>]*href="/" class="header__marca"}
  end

  test "membro logado não vê links públicos no rodapé e o logo leva ao ponto", %{conn: conn} do
    user = user_fixture()

    conn =
      post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})

    html = conn |> get(~p"/ponto") |> html_response(200)

    refute rodape(html) =~ ~s(href="/sobre")
    refute rodape(html) =~ ~s(href="/apoie")
    refute rodape(html) =~ "#contato"
    assert rodape(html) =~ "UFVision"
    assert html =~ ~r{<a [^>]*href="/ponto" class="header__marca"}
  end
end

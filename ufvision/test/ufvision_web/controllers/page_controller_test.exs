defmodule UfvisionWeb.PageControllerTest do
  use UfvisionWeb.ConnCase

  test "GET / (início)", %{conn: conn} do
    conn = get(conn, ~p"/")
    html = html_response(conn, 200)
    assert html =~ ~r{<title[^>]*>\s*Início\s+· UFVision\s*</title>}
    assert html =~ "Quem somos"
    assert html =~ "Entre em contato conosco"
    assert html =~ ~s(data-copiar="fly.vision@ufv.br")
    refute html =~ ~s(id="form-contato")
  end

  test "GET /sobre", %{conn: conn} do
    conn = get(conn, ~p"/sobre")
    assert html_response(conn, 200) =~ "Sobre a UFVision"
  end

  test "GET /apoie", %{conn: conn} do
    conn = get(conn, ~p"/apoie")
    assert html_response(conn, 200) =~ "Apoie a UFVision"
  end
end

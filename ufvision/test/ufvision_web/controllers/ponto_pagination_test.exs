defmodule UfvisionWeb.PontoPaginationTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Repo

  setup %{conn: conn} do
    user = user_fixture()
    base = ~U[2026-01-01 12:00:00Z]

    for day <- 0..39 do
      clock_in = DateTime.add(base, day * 86_400)

      Repo.insert!(%TimeEntry{
        user_id: user.id,
        clock_in_at: clock_in,
        clock_out_at: DateTime.add(clock_in, 3600)
      })
    end

    conn =
      post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})

    %{conn: conn}
  end

  test "mostra 30 linhas e o link para os mais antigos", %{conn: conn} do
    html = conn |> get(~p"/ponto?pagina=1") |> html_response(200)

    assert length(Regex.scan(~r/<tr[^>]*>\s*<td[^>]*>\d\d\/\d\d\/\d{4}/, html)) == 30
    assert html =~ "Página 1 de 2"
    assert html =~ "Mais antigos"
    assert html =~ "pagina=2"
    refute html =~ "Mais recentes"
  end

  test "segunda página tem o resto e link de volta", %{conn: conn} do
    html = conn |> get(~p"/ponto?pagina=2") |> html_response(200)

    assert length(Regex.scan(~r/<tr[^>]*>\s*<td[^>]*>\d\d\/\d\d\/\d{4}/, html)) == 10
    assert html =~ "Página 2 de 2"
    # a volta para a primeira página também chega com a lista aberta
    assert html =~ ~s(href="/ponto?pagina=1")
  end

  test "valores estranhos na URL não quebram a página", %{conn: conn} do
    for value <- ["abc", "-1", "0", "99999", "1;drop", ""] do
      assert conn |> get("/ponto?pagina=#{value}") |> html_response(200)
    end
  end
end

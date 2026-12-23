defmodule UfvisionWeb.HorasControllerTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  describe "membro comum" do
    test "vê só as próprias horas e o aviso de restrição", %{conn: conn} do
      me = user_fixture(%{name: "Maria Logada", role: :member})
      _other = user_fixture(%{name: "Joao Invisivel", role: :member})

      html = conn |> login(me) |> get(~p"/horas") |> html_response(200)

      assert html =~ "Maria Logada"
      refute html =~ "Joao Invisivel"
      assert html =~ "apenas as suas próprias horas"
    end

    test "não consegue ver os outros nem forçando o filtro na URL", %{conn: conn} do
      me = user_fixture(%{name: "Maria Logada", role: :member})
      _other = user_fixture(%{name: "Joao Invisivel", role: :member})

      html = conn |> login(me) |> get(~p"/horas?periodo=tudo&user_id=999") |> html_response(200)

      refute html =~ "Joao Invisivel"
    end
  end

  describe "capitão" do
    test "vê toda a equipe, sem o aviso de restrição", %{conn: conn} do
      captain = user_fixture(%{name: "Cap Logado", role: :captain})
      other = user_fixture(%{name: "Membro Visivel", role: :member})
      {:ok, _} = Attendance.clock_in(other)

      html = conn |> login(captain) |> get(~p"/horas") |> html_response(200)

      assert html =~ "Cap Logado"
      assert html =~ "Membro Visivel"
      assert html =~ "na sede"
      refute html =~ "apenas as suas próprias horas"
    end

    test "vê a foto de cada pessoa na linha dela, ou as iniciais", %{conn: conn} do
      captain = user_fixture(%{name: "Cap Logado", role: :captain})
      other = user_fixture(%{name: "Membro Visivel", role: :member})
      other |> Ecto.Changeset.change(photo_version: "abc") |> Ufvision.Repo.update!()

      rows =
        conn
        |> login(captain)
        |> get(~p"/horas")
        |> html_response(200)
        |> LazyHTML.from_document()
        |> LazyHTML.query(".tabela tbody tr")

      # sem horas, a ordem é a do nome
      assert [cap, member] = Enum.to_list(rows)
      assert cap |> LazyHTML.query(".avatar") |> LazyHTML.text() =~ "CL"

      assert member |> LazyHTML.query("img") |> LazyHTML.attribute("src") ==
               ["/membros/#{other.id}/foto?v=abc"]
    end
  end

  describe "filtro de período" do
    setup %{conn: conn} do
      %{conn: login(conn, user_fixture(%{role: :member}))}
    end

    test "padrão é 'Esta semana'", %{conn: conn} do
      html = conn |> get(~p"/horas") |> html_response(200)
      assert html =~ ~r/value="semana"[^>]*class="ativo"/
    end

    test "?periodo=mes marca 'Este mês'", %{conn: conn} do
      html = conn |> get(~p"/horas?periodo=mes") |> html_response(200)
      assert html =~ ~r/value="mes"[^>]*class="ativo"/
    end

    test "valor inválido cai no padrão, sem erro", %{conn: conn} do
      html = conn |> get(~p"/horas?periodo=hack") |> html_response(200)
      assert html =~ ~r/value="semana"[^>]*class="ativo"/
    end
  end

  test "sem login redireciona para o login", %{conn: conn} do
    conn = get(conn, ~p"/horas")
    assert redirected_to(conn) == ~p"/sessions/new"
  end
end

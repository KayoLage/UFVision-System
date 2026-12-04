defmodule UfvisionWeb.PontoControllerTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance

  # Login "de verdade" (cookie real), para podermos encadear várias requisições.
  setup %{conn: conn} do
    user = user_fixture()

    conn =
      post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})

    %{conn: conn, user: user}
  end

  describe "GET /ponto" do
    test "sem registros: fora da sede, botão de entrada e tabela vazia", %{conn: conn} do
      html = conn |> get(~p"/ponto") |> html_response(200)

      assert html =~ "Você está fora da sede"
      assert html =~ "Registrar entrada"
      assert html =~ "Nenhum registro ainda."
    end

    test "não mostra registros de outros membros", %{conn: conn} do
      other = user_fixture()
      {:ok, _} = Attendance.clock_in(other)

      html = conn |> get(~p"/ponto") |> html_response(200)
      assert html =~ "Nenhum registro ainda."
      assert html =~ "Você está fora da sede"
    end
  end

  describe "POST /ponto/entrada" do
    test "registra a entrada e passa a mostrar 'na sede'", %{conn: conn, user: user} do
      conn = post(conn, ~p"/ponto/entrada")

      assert redirected_to(conn) == ~p"/ponto"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Entrada registrada"
      assert Attendance.get_open_entry(user)

      html = conn |> get(~p"/ponto") |> html_response(200)
      assert html =~ "Você está na sede"
      assert html =~ "Registrar saída"
      assert html =~ "em andamento"
      refute html =~ "Nenhum registro ainda."
    end

    test "segunda entrada seguida é recusada e não duplica o registro", %{conn: conn, user: user} do
      conn = post(conn, ~p"/ponto/entrada")
      conn = post(conn, ~p"/ponto/entrada")

      assert redirected_to(conn) == ~p"/ponto"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "já tem"
      assert length(Attendance.list_entries(user)) == 1
    end
  end

  describe "POST /ponto/saida" do
    test "fecha o registro e volta para 'fora da sede'", %{conn: conn, user: user} do
      conn = post(conn, ~p"/ponto/entrada")
      conn = post(conn, ~p"/ponto/saida")

      assert redirected_to(conn) == ~p"/ponto"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Saída registrada"
      assert Attendance.get_open_entry(user) == nil

      html = conn |> get(~p"/ponto") |> html_response(200)
      assert html =~ "Você está fora da sede"
      assert html =~ "Registrar entrada"
      refute html =~ "em andamento"
      refute html =~ "Nenhum registro ainda."
    end

    test "sem entrada aberta mostra erro", %{conn: conn} do
      conn = post(conn, ~p"/ponto/saida")

      assert redirected_to(conn) == ~p"/ponto"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "não tem uma entrada"
    end
  end

  describe "sem login" do
    test "bater ponto exige autenticação e não cria nada" do
      conn = post(build_conn(), ~p"/ponto/entrada")
      assert redirected_to(conn) == ~p"/sessions/new"

      conn = post(build_conn(), ~p"/ponto/saida")
      assert redirected_to(conn) == ~p"/sessions/new"
    end
  end
end

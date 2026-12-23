defmodule UfvisionWeb.PontoLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance

  @here %{"latitude" => -20.76525, "longitude" => -42.8683, "accuracy" => 12}
  @far %{"latitude" => -20.7546, "longitude" => -42.8825, "accuracy" => 12}

  setup do
    %{user: user_fixture()}
  end

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  describe "entrada e saída" do
    setup %{conn: conn, user: user} do
      {:ok, view, _} = conn |> login(user) |> live(~p"/ponto")
      view |> element("#btn-registros") |> render_click()
      %{view: view}
    end

    test "na sede, registra as duas com a distância", %{view: view, user: user} do
      html = view |> element("#btn-entrada") |> render_hook("clock_in", @here)
      assert html =~ "Entrada registrada."
      assert html =~ "Você está na sede"
      assert html =~ "em andamento"

      assert render_hook(view, "clock_in", @here) =~ "já tem uma entrada"

      html = view |> element("#btn-saida") |> render_hook("clock_out", @here)
      assert html =~ "Saída registrada."
      assert html =~ "Você está fora da sede"
      refute html =~ "não verificada"

      assert [%{clock_in_distance_m: d_in, clock_out_distance_m: d_out, clock_out_verified: true}] =
               Attendance.list_entries(user)

      assert d_in < 5 and d_out < 5
      assert render_hook(view, "clock_out", @here) =~ "não tem uma entrada"
    end

    test "longe, sem permissão ou com dado inválido, a entrada é recusada", %{
      view: view,
      user: user
    } do
      assert render_hook(view, "clock_in", @far) =~ "não está dentro do raio da sede"
      assert render_hook(view, "clock_in", %{"error" => "denied"}) =~ "bloqueada"
      assert render_hook(view, "clock_in", %{"error" => "unavailable"}) =~ "peça o registro"

      assert render_hook(view, "clock_in", %{@here | "accuracy" => 3000}) =~
               "Localização imprecisa"

      assert render_hook(view, "clock_in", %{@here | "latitude" => "x"}) =~ "Não foi possível"
      assert Attendance.list_entries(user) == []
    end

    test "a saída longe ou sem localização é aceita e fica marcada", %{view: view, user: user} do
      for {location, label} <- [
            {@far, "km da sede)"},
            {%{"error" => "denied"}, "sem localização"}
          ] do
        render_hook(view, "clock_in", @here)
        html = render_hook(view, "clock_out", location)

        assert html =~ "sem confirmar que você estava na sede"
        assert html =~ "saída não verificada"
        assert html =~ label
        assert Attendance.get_open_entry(user) == nil
      end
    end

    test "a chefia vê a marca, que some depois de corrigida", %{view: view, user: user} do
      render_hook(view, "clock_in", @here)
      render_hook(view, "clock_out", @far)
      captain = user_fixture(%{role: :captain, sector: "Capitania"})
      conn = login(build_conn(), captain)

      assert conn |> get(~p"/horas/membros/#{user.id}") |> html_response(200) =~
               "saída não verificada"

      [entry] = Attendance.list_entries(user)

      {:ok, _} =
        Attendance.update_entry(captain, entry, %{
          "clock_in" => "2026-01-05T10:00",
          "clock_out" => "2026-01-05T12:00",
          "reason" => "Conferido com o membro."
        })

      refute conn |> get(~p"/horas/membros/#{user.id}") |> html_response(200) =~
               "saída não verificada"
    end
  end

  test "não mostra registros de outros membros", %{conn: conn, user: user} do
    {:ok, _} = Attendance.clock_in(user_fixture())
    html = conn |> login(user) |> get(~p"/ponto?pagina=1") |> html_response(200)
    assert html =~ "Nenhum registro ainda."
  end

  test "os registros vêm recolhidos, abrem no clique e continuam abertos ao bater o ponto",
       %{conn: conn, user: user} do
    {:ok, view, html} = conn |> login(user) |> live(~p"/ponto")
    assert html =~ "nenhum ainda"
    refute has_element?(view, "table")

    render_hook(view, "clock_in", @here)
    assert has_element?(view, "#btn-registros[aria-expanded=false]", "1 registro")
    refute has_element?(view, "table")

    view |> element("#btn-registros") |> render_click()
    assert has_element?(view, "#btn-registros[aria-expanded=true]")
    assert has_element?(view, "table .registro-aberto", "em andamento")

    render_hook(view, "clock_out", @here)
    assert has_element?(view, "table")

    view |> element("#btn-registros") |> render_click()
    refute has_element?(view, "table")
  end
end

defmodule UfvisionWeb.PontoLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.{Attendance, Repo}
  alias UfvisionWeb.CheckinQr

  @here %{"latitude" => -20.76525, "longitude" => -42.8683, "accuracy" => 12}
  @far %{"latitude" => -20.7546, "longitude" => -42.8825, "accuracy" => 12}

  setup do
    %{user: user_fixture()}
  end

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  defp scan(conn, token \\ CheckinQr.token()), do: get(conn, ~p"/ponto/qr/#{token}")

  describe "QR Code" do
    test "sem ler, não há botão de entrada e o evento forjado é recusado", %{
      conn: conn,
      user: user
    } do
      {:ok, view, html} = conn |> login(user) |> live(~p"/ponto")

      assert html =~ "Você está fora da sede"
      assert html =~ "Nenhum registro ainda."
      refute has_element?(view, "#btn-entrada")
      assert render_hook(view, "clock_in", @here) =~ "Leia o QR Code da tela da sede"
      assert Attendance.list_entries(user) == []
    end

    test "dá para ler antes de fazer login", %{conn: conn, user: user} do
      conn = scan(conn)
      assert redirected_to(conn) == ~p"/ponto"
      {:ok, view, _} = conn |> login(user) |> live(~p"/ponto")
      assert has_element?(view, "#btn-entrada")
    end

    test "código vencido ou inventado não libera", %{conn: conn, user: user} do
      conn = login(conn, user)
      old = CheckinQr.token(signed_at: System.system_time(:second) - 91)

      for token <- [old, "abc", CheckinQr.screen_key(user)] do
        conn = scan(conn, token)
        assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "venceu"
        {:ok, view, _} = live(conn, ~p"/ponto")
        refute has_element?(view, "#btn-entrada")
      end
    end

    test "a leitura vale 5 minutos" do
      now = System.system_time(:second)
      assert CheckinQr.scan_seconds_left(%{"qr_scanned_at" => now - 200}) in 99..100
      assert CheckinQr.scan_seconds_left(%{"qr_scanned_at" => now - 301}) == 0
      assert CheckinQr.scan_seconds_left(%{}) == 0
    end

    test "vencida com a página aberta, o botão some", %{conn: conn, user: user} do
      {:ok, view, _} = conn |> login(user) |> scan() |> live(~p"/ponto")
      send(view.pid, :scan_expired)
      refute has_element?(view, "#btn-entrada")
      assert render_hook(view, "clock_in", @here) =~ "Leia o QR Code"
    end
  end

  describe "entrada e saída" do
    setup %{conn: conn, user: user} do
      {:ok, view, _} = conn |> login(user) |> scan() |> live(~p"/ponto")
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
      assert render_hook(view, "clock_in", @far) =~ "km da sede"
      assert render_hook(view, "clock_in", %{"error" => "denied"}) =~ "bloqueada"
      assert render_hook(view, "clock_in", %{"error" => "unavailable"}) =~ "peça o registro"
      assert render_hook(view, "clock_in", %{@here | "accuracy" => 3000}) =~ "imprecisa"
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
    html = conn |> login(user) |> get(~p"/ponto") |> html_response(200)
    assert html =~ "Nenhum registro ainda."
  end

  describe "tela da sede" do
    test "chefia tem o link; membro não", %{conn: conn, user: user} do
      refute conn |> login(user) |> get(~p"/ponto") |> html_response(200) =~ "/sede/"

      head = user_fixture(%{role: :sector_head})
      assert build_conn() |> login(head) |> get(~p"/ponto") |> html_response(200) =~ "/sede/"
    end

    test "abre sem login, e o código que mostra e troca funciona", %{conn: conn, user: user} do
      head = user_fixture(%{role: :sector_head})
      {:ok, view, html} = live(conn, ~p"/sede/#{CheckinQr.screen_key(head)}")
      assert html =~ "<svg"

      first = qr_path(view)
      assert redirected_to(get(login(conn, user), first)) == ~p"/ponto"

      send(view.pid, :rotate)
      assert qr_path(view) =~ "/ponto/qr/"
    end

    test "link inválido, de membro ou de quem perdeu o cargo não abre", %{conn: conn, user: user} do
      head = user_fixture(%{role: :sector_head})
      key = CheckinQr.screen_key(head)
      {:ok, view, _} = live(conn, ~p"/sede/#{key}")

      head |> Ecto.Changeset.change(role: :member) |> Repo.update!()
      send(view.pid, :rotate)
      assert_redirect(view, ~p"/ponto")

      for key <- [key, "abc", CheckinQr.screen_key(user), CheckinQr.token()] do
        assert {:error, {:redirect, %{to: "/ponto"}}} = live(conn, ~p"/sede/#{key}")
      end
    end
  end

  defp qr_path(view) do
    [url] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#qr")
      |> LazyHTML.attribute("data-url")

    URI.parse(url).path
  end
end

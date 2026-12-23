defmodule UfvisionWeb.ContactControllerTest do
  use UfvisionWeb.ConnCase, async: true

  alias Ufvision.Contact.Message
  alias Ufvision.Repo

  @valid %{name: "Ana", email: "ana@exemplo.com", message: "Quero apoiar a equipe UFVision."}

  # O limite é por IP e a tabela é global: cada teste usa um IP próprio.
  defp unique_ip do
    n = System.unique_integer([:positive])
    {10, rem(div(n, 65_536), 256), rem(div(n, 256), 256), rem(n, 256)}
  end

  defp conn_from(ip), do: Map.put(build_conn(), :remote_ip, ip)

  setup %{conn: conn} do
    %{conn: %{conn | remote_ip: unique_ip()}}
  end

  test "a página inicial traz o formulário com token CSRF", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)

    assert html =~ ~s(name="contact[name]")
    assert html =~ ~s(name="contact[email]")
    assert html =~ ~s(name="contact[message]")
    assert html =~ ~s(name="_csrf_token")
  end

  describe "POST /contato" do
    test "envio válido grava, redireciona ao #contato e confirma no cartão", %{conn: conn} do
      conn = post(conn, ~p"/contato", contact: @valid)

      assert redirected_to(conn) == "/#contato"
      assert Phoenix.Flash.get(conn.assigns.flash, :contact) =~ "Mensagem recebida"
      assert Enum.any?(Repo.all(Message), &(&1.email == "ana@exemplo.com"))

      html = conn |> get(~p"/") |> html_response(200)
      assert html =~ "Mensagem recebida"
    end

    test "dados inválidos mostram os erros e mantêm o digitado", %{conn: conn} do
      conn = post(conn, ~p"/contato", contact: %{@valid | email: "invalido"})

      html = html_response(conn, 200)
      assert html =~ "e-mail inválido"
      assert html =~ ~s(value="Ana")
    end

    test "o que foi digitado volta escapado (sem XSS)", %{conn: conn} do
      evil = "\"><script>alert(1)</script>"
      conn = post(conn, ~p"/contato", contact: %{@valid | name: evil, email: "invalido"})

      html = html_response(conn, 200)
      refute html =~ "<script>alert(1)</script>"
      assert html =~ "&lt;script&gt;"
    end

    test "honeypot preenchido finge sucesso e não grava", %{conn: conn} do
      spam = "robo#{System.unique_integer([:positive])}@spam.example"

      conn =
        post(conn, ~p"/contato",
          contact: Map.merge(@valid, %{email: spam, website: "http://spam.example"})
        )

      assert redirected_to(conn) == "/#contato"
      assert Phoenix.Flash.get(conn.assigns.flash, :contact) =~ "Mensagem recebida"
      refute Enum.any?(Repo.all(Message), &(&1.email == spam))
    end

    test "sem parâmetros não causa erro 500", %{conn: conn} do
      conn = post(conn, ~p"/contato", %{})

      assert redirected_to(conn) == "/"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Preencha"
    end
  end

  describe "limite de envios" do
    test "atrás de um proxy, um visitante não gasta a cota do outro" do
      ip = unique_ip()

      send_from = fn visitor ->
        ip
        |> conn_from()
        |> put_req_header("x-forwarded-for", visitor)
        |> post(~p"/contato", contact: @valid)
        |> redirected_to()
      end

      for _ <- 1..5, do: assert(send_from.("203.0.113.7") == "/#contato")
      assert send_from.("203.0.113.7") == "/"
      assert send_from.("203.0.113.8") == "/#contato"
    end

    test "o 6º envio do mesmo IP é recusado; outro IP não é afetado" do
      ip = unique_ip()

      for _ <- 1..5 do
        assert redirected_to(post(conn_from(ip), ~p"/contato", contact: @valid)) == "/#contato"
      end

      conn = post(conn_from(ip), ~p"/contato", contact: @valid)
      assert redirected_to(conn) == "/"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Muitos envios"

      other = post(conn_from(unique_ip()), ~p"/contato", contact: @valid)
      assert redirected_to(other) == "/#contato"
    end
  end
end

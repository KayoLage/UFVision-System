defmodule UfvisionWeb.ContactControllerTest do
  use UfvisionWeb.ConnCase, async: true

  alias Ufvision.Contact

  @valid %{name: "Ana", email: "ana@exemplo.com", message: "Quero apoiar a equipe UFVision."}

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
      assert [%{email: "ana@exemplo.com"}] = Contact.list_messages()

      html = conn |> get(~p"/") |> html_response(200)
      assert html =~ "Mensagem recebida"
    end

    test "dados inválidos mostram os erros, mantêm o digitado e não gravam", %{conn: conn} do
      conn = post(conn, ~p"/contato", contact: %{@valid | email: "invalido"})

      html = html_response(conn, 200)
      assert html =~ "e-mail inválido"
      assert html =~ ~s(value="Ana")
      assert Contact.list_messages() == []
    end

    test "o que foi digitado volta escapado (sem XSS)", %{conn: conn} do
      evil = "\"><script>alert(1)</script>"
      conn = post(conn, ~p"/contato", contact: %{@valid | name: evil, email: "invalido"})

      html = html_response(conn, 200)
      refute html =~ "<script>alert(1)</script>"
      assert html =~ "&lt;script&gt;"
    end

    test "honeypot preenchido finge sucesso e não grava", %{conn: conn} do
      conn = post(conn, ~p"/contato", contact: Map.put(@valid, :website, "http://spam.example"))

      assert redirected_to(conn) == "/#contato"
      assert Phoenix.Flash.get(conn.assigns.flash, :contact) =~ "Mensagem recebida"
      assert Contact.list_messages() == []
    end

    test "sem parâmetros não causa erro 500", %{conn: conn} do
      conn = post(conn, ~p"/contato", %{})

      assert redirected_to(conn) == "/"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Preencha"
    end
  end
end

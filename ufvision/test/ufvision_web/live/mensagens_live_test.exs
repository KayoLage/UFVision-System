defmodule UfvisionWeb.MensagensLiveTest do
  use UfvisionWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.Contact

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  setup do
    {:ok, message} =
      Contact.create_message(%{
        name: "<b>Ana</b>",
        email: "ana?bcc=x@exemplo.com",
        message: "Quero apoiar a equipe."
      })

    %{message: message}
  end

  test "o capitão lê, responde e apaga", %{conn: conn, message: message} do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})
    {:ok, view, html} = conn |> login(captain) |> live(~p"/mensagens")

    assert html =~ "Quero apoiar a equipe."
    refute html =~ "<b>Ana</b>"
    # o endereço do visitante não consegue acrescentar campos ao e-mail
    assert html =~ "mailto:ana%3Fbcc%3Dx@exemplo.com?subject="

    assert render_hook(view, "delete", %{"id" => "abc"}) =~ "Não foi possível"
    html = view |> element("#mensagem-#{message.id} button", "Apagar") |> render_click()
    assert html =~ "Nenhuma mensagem ainda."
  end

  test "membro e chefe não abrem a página nem veem o link", %{conn: conn} do
    for role <- [:member, :sector_head] do
      conn = login(conn, user_fixture(%{role: role}))
      assert {:error, {:redirect, %{to: "/ponto"}}} = live(conn, ~p"/mensagens")
      refute conn |> get(~p"/ponto") |> html_response(200) =~ ~s(href="/mensagens")
    end
  end
end

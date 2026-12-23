defmodule UfvisionWeb.SenhaControllerTest do
  # async: false por causa do teste que desliga o envio de e-mail
  use UfvisionWeb.ConnCase, async: false

  import Ufvision.AccountsFixtures

  alias Ufvision.{Accounts, Repo}

  @new %{"password" => "cafe-com-pao", "password_confirmation" => "cafe-com-pao"}

  setup do
    n = System.unique_integer([:positive])
    %{member: user_fixture(%{name: "Ana <b>Lima</b>", email: "ana#{n}@ufv.br"})}
  end

  defp ask(email, conn \\ build_conn()),
    do: post(conn, ~p"/senha/esqueci", %{"senha" => %{"email" => email}})

  defp flash(conn, kind), do: Phoenix.Flash.get(conn.assigns.flash, kind)

  # endereço que chegou por e-mail
  defp link do
    assert_receive {:email, email}
    [url] = Regex.run(~r{http://\S+}, email.text_body)
    assert email.html_body =~ ~s(href="#{url}")
    URI.parse(url)
  end

  defp save(path, params), do: put(build_conn(), path, %{"conta" => params})

  defp login(user, password),
    do: post(build_conn(), ~p"/sessions", session: %{email: user.email, password: password})

  defp enters?(user, password), do: login(user, password).status == 302

  test "o link do e-mail troca a senha uma vez só e encerra as sessões abertas", ctx do
    session = login(ctx.member, valid_user_password())

    ask("  #{String.upcase(ctx.member.email)} ")
    assert_receive {:email, email} = message
    assert [{_name, to}] = email.to
    assert to == ctx.member.email
    assert email.html_body =~ "Ana &lt;b&gt;Lima&lt;/b&gt;"
    send(self(), message)
    path = link().path

    assert build_conn() |> get(path) |> html_response(200) =~ "Nova senha"
    # abrir o link (os programas de e-mail fazem isso sozinhos) não o gasta
    assert path |> save(@new) |> redirected_to() == "/sessions/new"

    assert enters?(ctx.member, "cafe-com-pao")
    refute enters?(ctx.member, valid_user_password())
    assert session |> get(~p"/ponto") |> redirected_to() == "/sessions/new"

    again = %{"password" => "outra-frase-boa", "password_confirmation" => "outra-frase-boa"}
    assert path |> save(again) |> redirected_to() == "/senha/esqueci"
    assert build_conn() |> get(path) |> redirected_to() == "/senha/esqueci"
    assert enters?(ctx.member, "cafe-com-pao")
  end

  test "e-mail sem conta recebe a mesma resposta, e nada é enviado", ctx do
    known = ask(ctx.member.email)
    assert_receive {:email, _}
    unknown = ask("ninguem@ufv.br")
    refute_receive {:email, _}, 100

    assert redirected_to(known) == redirected_to(unknown)

    assert String.replace(flash(known, :info), ctx.member.email, "ninguem@ufv.br") ==
             flash(unknown, :info)
  end

  test "o link aponta para o site, mesmo com o Host forjado", ctx do
    ask(ctx.member.email, %{build_conn() | host: "site-falso.com"})
    assert link().host == "localhost"
  end

  test "o link vale por 1 hora, e código inventado não vale", ctx do
    path = fn age ->
      data = {ctx.member.id, Accounts.password_stamp(ctx.member)}
      signed_at = System.system_time(:second) - age

      token =
        Phoenix.Token.sign(UfvisionWeb.Endpoint, "password reset", data, signed_at: signed_at)

      "/senha/nova/#{token}"
    end

    assert build_conn() |> get(path.(59 * 60)) |> html_response(200)

    for bad <- [path.(61 * 60), "/senha/nova/inventado", path.(0) <> "x"] do
      assert build_conn() |> get(bad) |> redirected_to() == "/senha/esqueci"
      assert bad |> save(@new) |> redirected_to() == "/senha/esqueci"
    end

    assert enters?(ctx.member, valid_user_password())
  end

  test "senha fraca, diferente da confirmação ou ausente não é gravada", ctx do
    ask(ctx.member.email)
    path = link().path

    for {params, message} <- [
          {%{"password" => "12345678", "password_confirmation" => "12345678"}, "adivinhar"},
          {%{"password" => "cafe-com-pao", "password_confirmation" => "outra"}, "não conferem"},
          {%{"password" => "cafe-com-pao"}, "Confirmação"},
          {%{}, "Nova senha: é obrigatória"},
          {"texto", "Nova senha: é obrigatória"}
        ] do
      assert path |> save(params) |> html_response(200) =~ message
    end

    assert enters?(ctx.member, valid_user_password())
  end

  test "o quarto pedido em 15 minutos não manda outro e-mail", ctx do
    for _ <- 1..3 do
      ask(ctx.member.email)
      assert_receive {:email, _}
    end

    # escrever o e-mail de outro jeito não escapa do limite
    blocked = ask(String.upcase(ctx.member.email))
    assert flash(blocked, :error) =~ "Muitos pedidos"
    refute_receive {:email, _}, 100
  end

  test "quem errou a senha até bloquear o login volta a entrar", ctx do
    for _ <- 1..5, do: login(ctx.member, "errada")
    assert login(ctx.member, valid_user_password()).status == 429

    ask(ctx.member.email)
    save(link().path, @new)
    assert enters?(ctx.member, "cafe-com-pao")
  end

  test "com senha provisória, a senha criada pelo link já é a definitiva", ctx do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})
    {:ok, provisional, _temp} = Accounts.reset_password_by(captain, ctx.member)
    assert provisional.must_change_password

    ask(ctx.member.email)
    save(link().path, @new)
    refute Repo.reload!(ctx.member).must_change_password
  end

  test "sem servidor de e-mail, a tela manda pedir ao capitão", ctx do
    from = Application.fetch_env!(:ufvision, :mail_from)
    Application.put_env(:ufvision, :mail_from, nil)
    on_exit(fn -> Application.put_env(:ufvision, :mail_from, from) end)

    html = build_conn() |> get(~p"/senha/esqueci") |> html_response(200)
    assert html =~ "Peça ao capitão do seu setor"
    refute html =~ "form-esqueci"

    ask(ctx.member.email)
    refute_receive {:email, _}, 100

    # logado, não promete um e-mail que não vai chegar
    asked = post(login(ctx.member, valid_user_password()), ~p"/senha/esqueci")
    assert redirected_to(asked) == "/senha/esqueci"
    assert flash(asked, :info) == nil
  end

  test "logado, o link vai para o e-mail da própria conta, seja qual for o enviado", ctx do
    other = user_fixture()
    conn = login(ctx.member, valid_user_password())
    page = conn |> get(~p"/conta/senha") |> html_response(200) |> LazyHTML.from_document()
    form = LazyHTML.query(page, "#form-esqueci")
    assert LazyHTML.attribute(form, "action") == ["/senha/esqueci"]

    sent = ask(other.email, conn)
    assert_receive {:email, %{to: [{_name, to}]}}
    assert to == ctx.member.email
    assert redirected_to(sent) == "/conta/senha"
    assert flash(sent, :info) =~ "Enviamos para #{ctx.member.email} um link"
  end

  test "Minha conta leva à página da senha, que volta para ela depois da troca", ctx do
    conn = login(ctx.member, valid_user_password())
    account = conn |> get(~p"/conta") |> html_response(200)
    assert account =~ ~s(href="/conta/senha")
    refute account =~ ~s(type="password")

    changed =
      put(conn, ~p"/conta/senha", %{
        "conta" => Map.put(@new, "current_password", valid_user_password())
      })

    assert redirected_to(changed) == "/conta"
    assert changed |> get(~p"/conta") |> html_response(200) =~ "Senha alterada."
  end
end

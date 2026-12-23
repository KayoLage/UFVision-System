defmodule UfvisionWeb.UsuariosControllerTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Accounts
  alias Ufvision.Accounts.User
  alias Ufvision.Repo

  defp login(conn, user, password \\ valid_user_password()) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: password})
  end

  setup do
    %{
      captain: user_fixture(%{name: "Cap", role: :captain, sector: "Capitania"}),
      head: user_fixture(%{name: "Chefe Soft", role: :sector_head, sector: "Software"}),
      member: user_fixture(%{name: "Membro Soft", role: :member, sector: "Software"}),
      outsider: user_fixture(%{name: "Membro Mec", role: :member, sector: "Mecânica"})
    }
  end

  defp form(overrides \\ %{}) do
    %{
      "usuario" =>
        Map.merge(
          %{
            "name" => "Fulana Nova",
            "email" => unique_user_email(),
            "role" => "member",
            "sector" => "Software"
          },
          overrides
        )
    }
  end

  test "a lista de membros mostra a foto de quem enviou uma", ctx do
    ctx.member |> Ecto.Changeset.change(photo_version: "abc") |> Repo.update!()

    rows =
      ctx.conn
      |> login(ctx.head)
      |> get(~p"/usuarios")
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query(".tabela tbody tr")

    # o capitão de Software só vê o membro do setor dele
    assert [row] = Enum.to_list(rows)

    assert row |> LazyHTML.query("img") |> LazyHTML.attribute("src") ==
             ["/membros/#{ctx.member.id}/foto?v=abc"]
  end

  describe "não existe cadastro público" do
    test "visitante é mandado para o login", %{conn: conn, member: member} do
      for path <- [~p"/usuarios", ~p"/usuarios/novo"] do
        assert redirected_to(get(conn, path)) == "/sessions/new"
      end

      assert redirected_to(post(conn, ~p"/usuarios", form())) == "/sessions/new"
      assert redirected_to(post(conn, ~p"/usuarios/#{member.id}/senha")) == "/sessions/new"
      assert Repo.aggregate(User, :count) == 4
    end

    test "membro comum não vê nem cria", %{conn: conn, member: member} do
      conn = login(conn, member)

      assert redirected_to(get(conn, ~p"/usuarios")) == "/ponto"
      assert redirected_to(get(conn, ~p"/usuarios/novo")) == "/ponto"
      assert redirected_to(post(conn, ~p"/usuarios", form())) == "/ponto"
      assert Repo.aggregate(User, :count) == 4
    end

    test "o menu de membro comum não mostra 'Membros'", %{conn: conn, member: member} do
      html = conn |> login(member) |> get(~p"/ponto") |> html_response(200)
      refute html =~ ~s(href="/usuarios")
      assert html =~ "Minha conta"
    end
  end

  describe "capitão" do
    test "cria conta e vê a senha provisória uma única vez", %{conn: conn, captain: captain} do
      conn =
        conn
        |> login(captain)
        |> post(~p"/usuarios", form(%{"sector" => "Capitania", "captaincy" => "Mecânica"}))

      html = html_response(conn, 200)
      assert html =~ "Conta criada"
      assert get_resp_header(conn, "cache-control") == ["no-store"]

      [temp] = Regex.run(~r/senha-temporaria">([A-Z2-9]{10})</, html, capture: :all_but_first)

      user = Accounts.get_user_by(email: Accounts.get_user_by(name: "Fulana Nova").email)
      assert user.role == :sector_head and user.sector == "Mecânica" and user.must_change_password
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(user.email, temp)

      # a senha não reaparece em nenhuma outra página
      refute conn |> recycle() |> get(~p"/usuarios") |> html_response(200) =~ temp
    end

    test "e-mail repetido reexibe o formulário com erro", %{
      conn: conn,
      captain: captain,
      member: member
    } do
      html =
        conn
        |> login(captain)
        |> post(~p"/usuarios", form(%{"email" => member.email}))
        |> html_response(200)

      assert html =~ "aviso--erro"
      assert html =~ "E-mail"
      assert Repo.aggregate(User, :count) == 4
    end

    test "o formulário oferece os setores e os cargos da Capitania, e guarda a escolha", ctx do
      conn = login(ctx.conn, ctx.captain)
      html = conn |> get(~p"/usuarios/novo") |> html_response(200)

      for name <- ~w(Gestão Hardware Mecânica),
          do: assert(html =~ ~r/value="#{name}">\s*Capitão #{name}\s*</)

      # cargos ocupados não podem ser escolhidos no cadastro
      assert html =~ ~r/value="Capitania" disabled>\s*Capitão Geral \(hoje: Cap\)/
      assert html =~ ~r/value="Software" disabled>\s*Capitão Software \(hoje: Chefe Soft\)/

      choice = %{"sector" => "Capitania", "captaincy" => "Gestão", "email" => ctx.member.email}
      html = conn |> recycle() |> post(~p"/usuarios", form(choice)) |> html_response(200)
      assert html =~ ~r/value="Gestão" selected>\s*Capitão Gestão/
    end

    test "passa o cargo de capitão geral e perde o acesso na hora", ctx do
      conn = login(ctx.conn, ctx.captain)

      for user <- [ctx.captain, ctx.head],
          do: UfvisionWeb.Endpoint.subscribe("users_sessions:#{user.id}")

      choice = %{"sector" => "Capitania", "captaincy" => "Capitania"}
      path = ~p"/usuarios/#{ctx.head}/cargo"
      html = conn |> put(path, usuario: choice) |> html_response(200)
      assert html =~ "Seu novo setor: escolha em que setor você vai ficar"

      conn = put(conn, path, usuario: Map.put(choice, "outgoing_sector", "Hardware"))
      assert redirected_to(conn) == "/ponto"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Cap agora é Membro (Hardware)."
      for _ <- 1..2, do: assert_receive(%{event: "disconnect"})
      assert conn |> get(~p"/usuarios") |> redirected_to() == "/ponto"
    end

    test "redefine a senha de um membro", %{conn: conn, captain: captain, member: member} do
      conn = conn |> login(captain) |> post(~p"/usuarios/#{member.id}/senha")
      html = html_response(conn, 200)
      assert html =~ "Senha redefinida"

      [temp] = Regex.run(~r/senha-temporaria">([A-Z2-9]{10})</, html, capture: :all_but_first)
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(member.email, temp)

      assert {:error, _} =
               Accounts.authenticate_by_email_and_pass(member.email, valid_user_password())
    end

    test "altera o cargo de um membro, e as telas abertas dele caem", ctx do
      conn = login(ctx.conn, ctx.captain)
      path = ~p"/usuarios/#{ctx.member}/cargo"
      assert conn |> get(~p"/usuarios") |> html_response(200) =~ ~s(href="#{path}")
      assert conn |> get(path) |> html_response(200) =~ ~r/value="Software" selected/

      html = conn |> put(path, usuario: %{"sector" => "Capitania"}) |> html_response(200)
      assert html =~ "escolha o cargo na Capitania"

      UfvisionWeb.Endpoint.subscribe("users_sessions:#{ctx.member.id}")
      choice = %{"sector" => "Capitania", "captaincy" => "Software"}
      conn = put(conn, path, usuario: choice)
      assert redirected_to(conn) == "/usuarios"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "agora é Capitão Software"
      assert_receive %{event: "disconnect"}
    end

    test "não redefine a própria senha por aqui", %{conn: conn, captain: captain} do
      conn = conn |> login(captain) |> post(~p"/usuarios/#{captain.id}/senha")
      assert redirected_to(conn) == "/ponto"

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(captain.email, valid_user_password())
    end
  end

  describe "chefe de setor" do
    test "só vê os membros do próprio setor", %{conn: conn, head: head} do
      html = conn |> login(head) |> get(~p"/usuarios") |> html_response(200)
      assert html =~ "Membro Soft"
      refute html =~ "Membro Mec"
    end

    test "criar conta forjando cargo/setor ainda gera MEMBRO do próprio setor", %{
      conn: conn,
      head: head
    } do
      conn =
        conn
        |> login(head)
        |> post(~p"/usuarios", form(%{"role" => "captain", "sector" => "Capitania"}))

      assert html_response(conn, 200) =~ "Conta criada"

      user = Accounts.get_user_by(name: "Fulana Nova")
      assert user.role == :member
      assert user.sector == "Software"
    end

    test "não altera cargo, nem de membro do próprio setor", ctx do
      conn = login(ctx.conn, ctx.head)
      refute conn |> get(~p"/usuarios") |> html_response(200) =~ "Alterar cargo"

      for id <- [ctx.member.id, ctx.head.id, 0, "abc", "99999999999999999999"] do
        choice = %{"sector" => "Capitania", "captaincy" => "Capitania"}
        assert conn |> get(~p"/usuarios/#{id}/cargo") |> redirected_to() == "/ponto"

        assert conn |> put(~p"/usuarios/#{id}/cargo", usuario: choice) |> redirected_to() ==
                 "/ponto"
      end

      assert Accounts.get_user(ctx.member.id).role == :member
    end

    test "não redefine senha de membro de outro setor", %{
      conn: conn,
      head: head,
      outsider: outsider
    } do
      conn = conn |> login(head) |> post(~p"/usuarios/#{outsider.id}/senha")
      assert redirected_to(conn) == "/ponto"

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(outsider.email, valid_user_password())
    end

    test "ids inválidos têm a mesma resposta", %{conn: conn, head: head} do
      conn = login(conn, head)

      for id <- ["abc", "0", "-1", "999999999", "99999999999999999999"] do
        assert redirected_to(post(conn, "/usuarios/#{id}/senha")) == "/ponto"
      end
    end
  end

  describe "senha provisória obriga a trocar" do
    setup %{captain: captain} do
      {:ok, user, temp} =
        Accounts.create_user_by(captain, %{
          "name" => "Recém Chegado",
          "email" => unique_user_email(),
          "sector" => "Software"
        })

      %{novo: user, temp: temp}
    end

    test "toda a área da equipe redireciona para a troca", %{conn: conn, novo: novo, temp: temp} do
      conn = login(conn, novo, temp)

      for path <- [~p"/ponto", ~p"/horas", ~p"/faltas", ~p"/usuarios"] do
        assert redirected_to(get(conn, path)) == "/conta/senha"
      end

      assert redirected_to(post(conn, ~p"/faltas")) == "/conta/senha"
    end

    test "a tela de troca abre e avisa que a senha é provisória", %{
      conn: conn,
      novo: novo,
      temp: temp
    } do
      html = conn |> login(novo, temp) |> get(~p"/conta/senha") |> html_response(200)
      assert html =~ "provisória"
    end

    test "depois de trocar, tudo é liberado", %{conn: conn, novo: novo, temp: temp} do
      conn = login(conn, novo, temp)

      conn =
        put(conn, ~p"/conta/senha", %{
          "conta" => %{
            "password" => "senha-definitiva-1",
            "password_confirmation" => "senha-definitiva-1"
          }
        })

      assert redirected_to(conn) == "/ponto"
      assert html_response(get(conn, ~p"/ponto"), 200)
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(novo.email, "senha-definitiva-1")
    end
  end

  describe "matrícula" do
    defp save_own(conn, number),
      do: put(conn, ~p"/conta/perfil", %{"perfil" => %{"registration_number" => number}})

    test "é opcional no cadastro, e o capitão a vê na lista", %{conn: conn, captain: captain} do
      conn = login(conn, captain)

      for {name, number} <- [{"Com Matrícula", " 004321 "}, {"Sem Matrícula", ""}] do
        params = %{
          "name" => name,
          "email" => unique_user_email(),
          "sector" => "Software",
          "registration_number" => number
        }

        assert conn |> post(~p"/usuarios", %{"usuario" => params}) |> html_response(200) =~ name
      end

      assert Repo.get_by!(User, name: "Com Matrícula").registration_number == "004321"
      assert Repo.get_by!(User, name: "Sem Matrícula").registration_number == nil
      assert conn |> get(~p"/usuarios") |> html_response(200) =~ "004321"
    end

    test "cada pessoa preenche, corrige e apaga a própria", %{conn: conn, member: member} do
      conn = login(conn, member)

      for {typed, saved} <- [{"4321", "4321"}, {"98765", "98765"}, {"", nil}] do
        assert redirected_to(save_own(conn, typed)) == "/conta"
        assert Repo.reload!(member).registration_number == saved
      end
    end

    test "recusa o que não é número e a de outra pessoa", ctx do
      ctx.conn |> login(ctx.head) |> save_own("4321")
      conn = login(build_conn(), ctx.member)

      for {typed, error} <- [
            {"ES4321", "use só os números"},
            {"4321a", "use só os números"},
            {"43.21", "use só os números"},
            {"43 21", "use só os números"},
            {"-4321", "use só os números"},
            {"４３２１", "use só os números"},
            {"12", "use só os números"},
            {"4321", "já está em outra conta"}
          ] do
        html = conn |> save_own(typed) |> html_response(200)
        assert html =~ "Matrícula: #{error}"
      end

      assert Repo.reload!(ctx.member).registration_number == nil
    end

    test "cargo, setor, e-mail e senha não mudam por aqui, mesmo forjados", ctx do
      forged = %{
        "registration_number" => "4321",
        "role" => "captain",
        "sector" => "Capitania",
        "email" => "outro@ufv.br",
        "must_change_password" => "true",
        "photo_version" => "abc"
      }

      ctx.conn |> login(ctx.member) |> put(~p"/conta/perfil", %{"perfil" => forged})
      saved = Repo.reload!(ctx.member)

      assert saved == %{
               ctx.member
               | registration_number: "4321",
                 password: nil,
                 updated_at: saved.updated_at
             }
    end
  end

  describe "sessão aberta em outro aparelho" do
    defp change_password(conn, new) do
      put(conn, ~p"/conta/senha", %{
        "conta" => %{
          "password" => new,
          "password_confirmation" => new
        }
      })
    end

    test "cai quando a pessoa troca a senha; a que trocou continua", %{member: member} do
      [mine, other] = for _ <- 1..2, do: login(build_conn(), member)
      assert html_response(get(other, ~p"/ponto"), 200)

      UfvisionWeb.Endpoint.subscribe("users_sessions:#{member.id}")
      mine = change_password(mine, "cafe-com-pao")
      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect"}

      assert redirected_to(get(other, ~p"/ponto")) == "/sessions/new"
      assert html_response(get(mine, ~p"/ponto"), 200)
    end

    test "cai quando o capitão redefine a senha, mesmo depois da nova", ctx do
      other = login(build_conn(), ctx.member)
      {:ok, reset, _temp} = Accounts.reset_password_by(ctx.head, ctx.member)
      assert redirected_to(get(other, ~p"/conta/senha")) == "/sessions/new"

      new = %{"password" => "cafe-com-pao", "password_confirmation" => "cafe-com-pao"}
      {:ok, _} = Accounts.change_password(reset, new)
      assert redirected_to(get(other, ~p"/ponto")) == "/sessions/new"
    end

    test "um cookie copiado deixa de valer 12 horas depois do login", %{member: member} do
      session = build_conn() |> login(member) |> get_session()

      open = fn seconds ->
        copied = %{session | "logged_in_at" => session["logged_in_at"] - seconds}
        build_conn() |> init_test_session(copied) |> get(~p"/ponto")
      end

      assert html_response(open.(11 * 3600), 200)
      assert redirected_to(open.(12 * 3600)) == "/sessions/new"
    end
  end

  describe "desativar conta" do
    defp deactivate(conn, user, name),
      do: post(conn, ~p"/usuarios/#{user.id}/desativar", %{"confirmacao" => name})

    defp cells(conn, selector) do
      conn
      |> get(~p"/usuarios")
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query(selector)
      |> LazyHTML.text()
    end

    test "com o nome certo, a pessoa sai na hora e vai para as desativadas", ctx do
      conn = login(ctx.conn, ctx.captain)
      open = login(build_conn(), ctx.member)
      assert html_response(get(open, ~p"/ponto"), 200)
      assert cells(conn, "details.desativadas") == ""

      page = conn |> get(~p"/usuarios/#{ctx.member.id}/desativar") |> html_response(200)
      assert page =~ "digite o nome de usuário: Membro Soft"

      UfvisionWeb.Endpoint.subscribe("users_sessions:#{ctx.member.id}")
      done = deactivate(conn, ctx.member, "Membro Soft")
      assert redirected_to(done) == "/usuarios"
      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect"}

      assert redirected_to(get(open, ~p"/ponto")) == "/sessions/new"
      again = login(build_conn(), ctx.member)
      assert html_response(again, 200) =~ "E-mail ou senha incorretos."

      assert cells(conn, "details.desativadas tbody") =~ "Membro Soft"
      refute cells(conn, ".container > .tabela-wrap tbody") =~ "Membro Soft"
    end

    test "com o nome errado, avisa e não muda nada", %{conn: conn} = ctx do
      conn = login(conn, ctx.captain)
      html = conn |> deactivate(ctx.member, "Membro") |> html_response(200)
      assert html =~ "O nome não confere"
      assert conn |> post(~p"/usuarios/#{ctx.member.id}/desativar") |> html_response(200)

      assert Repo.reload!(ctx.member).deactivated_at == nil
    end

    test "sem permissão ou com id inválido, a mesma resposta", ctx do
      head = login(ctx.conn, ctx.head)
      member = login(build_conn(), ctx.member)

      for {conn, id} <- [
            {head, ctx.outsider.id},
            {head, ctx.captain.id},
            {head, 0},
            {head, "x"},
            {member, ctx.outsider.id}
          ] do
        assert redirected_to(get(conn, ~p"/usuarios/#{id}/desativar")) == "/ponto"

        for path <- [~p"/usuarios/#{id}/desativar", ~p"/usuarios/#{id}/reativar"],
            do:
              assert(
                redirected_to(post(conn, path, %{"confirmacao" => "Membro Mec"})) == "/ponto"
              )
      end

      visitor = post(build_conn(), ~p"/usuarios/#{ctx.member.id}/desativar")
      assert redirected_to(visitor) == "/sessions/new"
      assert Repo.reload!(ctx.outsider).deactivated_at == nil
    end

    test "reativar devolve o acesso", %{conn: conn} = ctx do
      conn = login(conn, ctx.head)
      deactivate(conn, ctx.member, "Membro Soft")

      conn = post(conn, ~p"/usuarios/#{ctx.member.id}/reativar")
      assert redirected_to(conn) == "/usuarios"
      assert redirected_to(login(build_conn(), ctx.member)) == "/ponto"
      assert cells(conn, ".container > .tabela-wrap tbody") =~ "Membro Soft"
    end
  end

  describe "troca da própria senha" do
    defp put_password(conn, password, confirmation) do
      put(conn, ~p"/conta/senha", %{
        "conta" => %{"password" => password, "password_confirmation" => confirmation}
      })
    end

    test "Minha conta leva à página, que troca sem pedir a senha atual", ctx do
      conn = login(ctx.conn, ctx.member)
      account = conn |> get(~p"/conta") |> html_response(200)
      assert account =~ ~s(href="/conta/senha")
      refute account =~ ~s(type="password")

      # só a nova e a repetição dela
      page = conn |> get(~p"/conta/senha") |> html_response(200) |> LazyHTML.from_document()

      assert page |> LazyHTML.query("input[type=password]") |> LazyHTML.attribute("name") ==
               ["conta[password]", "conta[password_confirmation]"]

      conn = put_password(conn, "nova-senha-123", "nova-senha-123")
      assert redirected_to(conn) == "/conta"
      assert conn |> get(~p"/conta") |> html_response(200) =~ "Senha alterada."

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(ctx.member.email, "nova-senha-123")
    end

    test "a mesma senha é recusada, com o motivo", %{conn: conn, member: member} do
      same = valid_user_password()
      html = conn |> login(member) |> put_password(same, same) |> html_response(200)
      assert html =~ "a nova senha deve ser diferente da atual"
    end

    test "confirmação diferente mostra erro", %{conn: conn, member: member} do
      conn = conn |> login(member) |> put_password("nova-senha-123", "diferente-123")
      assert html_response(conn, 200) =~ "as senhas não conferem"

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(member.email, valid_user_password())
    end

    test "corpo adulterado não quebra nem troca", %{conn: conn, member: member} do
      conn = login(conn, member)
      assert html_response(put(conn, ~p"/conta/senha", %{}), 200) =~ "Preencha"
      assert html_response(put(conn, ~p"/conta/senha", %{"conta" => "x"}), 200) =~ "Preencha"
      assert html_response(put_password(conn, %{"a" => "b"}, "x"), 200) =~ "Nova senha"

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(member.email, valid_user_password())
    end

    test "limita as tentativas: a recusa da senha igual não serve para adivinhá-la", ctx do
      conn = login(ctx.conn, ctx.member)

      for _ <- 1..5,
          do: assert(html_response(put_password(conn, "chute-qualquer", "outro"), 200))

      # enquanto bloqueado, nem uma troca válida passa
      blocked = put_password(conn, "nova-senha-123", "nova-senha-123")
      assert html_response(blocked, 429) =~ "Muitas tentativas"

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(ctx.member.email, valid_user_password())
    end

    test "sem login é barrado", %{conn: conn} do
      assert redirected_to(get(conn, ~p"/conta/senha")) == "/sessions/new"
      assert redirected_to(put(conn, ~p"/conta/senha", %{})) == "/sessions/new"
    end
  end
end

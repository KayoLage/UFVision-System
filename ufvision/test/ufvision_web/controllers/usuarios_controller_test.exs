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
      assert html =~ "Trocar senha"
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
            "current_password" => temp,
            "password" => "senha-definitiva-1",
            "password_confirmation" => "senha-definitiva-1"
          }
        })

      assert redirected_to(conn) == "/ponto"
      assert html_response(get(conn, ~p"/ponto"), 200)
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(novo.email, "senha-definitiva-1")
    end
  end

  describe "troca da própria senha" do
    test "senha atual errada não troca", %{conn: conn, member: member} do
      conn =
        conn
        |> login(member)
        |> put(~p"/conta/senha", %{
          "conta" => %{
            "current_password" => "errada",
            "password" => "nova-senha-123",
            "password_confirmation" => "nova-senha-123"
          }
        })

      assert html_response(conn, 200) =~ "senha atual incorreta"

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(member.email, valid_user_password())
    end

    test "confirmação diferente mostra erro", %{conn: conn, member: member} do
      html =
        conn
        |> login(member)
        |> put(~p"/conta/senha", %{
          "conta" => %{
            "current_password" => valid_user_password(),
            "password" => "nova-senha-123",
            "password_confirmation" => "diferente-123"
          }
        })
        |> html_response(200)

      assert html =~ "as senhas não conferem"
    end

    test "corpo adulterado não quebra", %{conn: conn, member: member} do
      conn = login(conn, member)
      assert html_response(put(conn, ~p"/conta/senha", %{}), 200) =~ "Preencha"

      assert html_response(
               put(conn, ~p"/conta/senha", %{"conta" => %{"current_password" => %{"a" => "b"}}}),
               200
             ) =~ "Preencha"
    end

    test "limita tentativas de senha atual (anti força-bruta)", %{conn: conn, member: member} do
      conn = login(conn, member)

      bad = %{
        "conta" => %{
          "current_password" => "errada",
          "password" => "nova-senha-123",
          "password_confirmation" => "nova-senha-123"
        }
      }

      for _ <- 1..5,
          do:
            assert(
              html_response(put(conn, ~p"/conta/senha", bad), 200) =~ "senha atual incorreta"
            )

      blocked = put(conn, ~p"/conta/senha", bad)
      assert html_response(blocked, 429) =~ "Muitas tentativas"

      # mesmo com a senha CERTA, enquanto bloqueado, não troca
      good = put_in(bad, ["conta", "current_password"], valid_user_password())
      assert html_response(put(conn, ~p"/conta/senha", good), 429)

      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(member.email, valid_user_password())
    end

    test "sem login é barrado", %{conn: conn} do
      assert redirected_to(get(conn, ~p"/conta/senha")) == "/sessions/new"
      assert redirected_to(put(conn, ~p"/conta/senha", %{})) == "/sessions/new"
    end
  end
end

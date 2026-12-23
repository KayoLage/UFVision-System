defmodule Ufvision.AccountsManagementTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Accounts
  alias Ufvision.Accounts.User

  setup do
    %{
      captain: user_fixture(%{role: :captain, sector: "Capitania"}),
      head: user_fixture(%{role: :sector_head, sector: "Software"}),
      member: user_fixture(%{role: :member, sector: "Software"})
    }
  end

  defp new_attrs(overrides \\ %{}) do
    Map.merge(
      %{
        "name" => "Pessoa Nova",
        "email" => unique_user_email(),
        "role" => "member",
        "sector" => "Software"
      },
      overrides
    )
  end

  describe "create_user_by/2" do
    test "capitão geral cria o capitão de um setor, com senha provisória", %{captain: captain} do
      attrs = new_attrs(%{"sector" => "Capitania", "captaincy" => "Mecânica"})

      assert {:ok,
              %User{role: :sector_head, sector: "Mecânica", must_change_password: true} = user,
              temp} =
               Accounts.create_user_by(captain, attrs)

      assert byte_size(temp) == 10
      # a senha provisória realmente funciona no login
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(user.email, temp)
    end

    test "a senha provisória não fica gravada em texto puro", %{captain: captain} do
      {:ok, user, temp} = Accounts.create_user_by(captain, new_attrs())
      refute user.password_hash =~ temp
      assert user.password_hash =~ "pbkdf2"
    end

    test "chefe só cria MEMBRO do PRÓPRIO setor, mesmo forjando o formulário", %{head: head} do
      forged = new_attrs(%{"role" => "captain", "sector" => "Capitania"})

      assert {:ok, %User{role: :member, sector: "Software"}, _} =
               Accounts.create_user_by(head, forged)
    end

    test "aceita chaves atom (uso em scripts/testes)", %{captain: captain} do
      assert {:ok, %User{}, _} =
               Accounts.create_user_by(captain, %{
                 name: "Atom Key",
                 email: unique_user_email(),
                 sector: "Hardware"
               })
    end

    test "membro comum não cria conta", %{member: member} do
      assert {:error, :forbidden} = Accounts.create_user_by(member, new_attrs())
    end

    test "e-mail repetido é recusado (sem diferenciar maiúsculas)", %{
      captain: captain,
      member: member
    } do
      attrs = new_attrs(%{"email" => String.upcase(member.email)})
      assert {:error, changeset} = Accounts.create_user_by(captain, attrs)
      assert %{email: [_ | _]} = errors_on(changeset)
    end

    test "na Capitania o cargo é obrigatório; fora dela, é sempre membro", %{captain: captain} do
      no_position = new_attrs(%{"sector" => "Capitania"})
      assert {:error, changeset} = Accounts.create_user_by(captain, no_position)
      assert %{role: ["escolha o cargo na Capitania"]} = errors_on(changeset)

      for {captaincy, message} <- [
            {"Capitania", "já é Capitão Geral"},
            {"Software", "já é Capitão Software"}
          ] do
        taken = Map.put(no_position, "captaincy", captaincy)
        assert {:error, changeset} = Accounts.create_user_by(captain, taken)
        assert hd(errors_on(changeset).role) =~ message
      end

      forged = new_attrs(%{"role" => "captain", "captaincy" => "Capitania"})

      assert {:ok, %User{role: :member, sector: "Software"}, _} =
               Accounts.create_user_by(captain, forged)
    end

    test "não dá para inventar setor", %{captain: captain} do
      for overrides <- [
            %{"sector" => "Marketing"},
            %{"sector" => "Capitania", "captaincy" => "Marketing"}
          ] do
        assert {:error, changeset} = Accounts.create_user_by(captain, new_attrs(overrides))
        assert %{sector: ["não existe"]} = errors_on(changeset)
      end
    end

    test "campos obrigatórios", %{captain: captain} do
      assert {:error, changeset} = Accounts.create_user_by(captain, %{})
      assert %{name: _, email: _, sector: _} = errors_on(changeset)
    end

    test "must_change_password não pode ser forjado para false", %{captain: captain} do
      attrs = Map.put(new_attrs(), "must_change_password", "false")
      assert {:ok, %User{must_change_password: true}, _} = Accounts.create_user_by(captain, attrs)
    end
  end

  describe "permissões" do
    test "o capitão de um setor também é da Capitania", %{head: head, member: member} do
      assert Accounts.sectors_of(head) == ["Software", "Capitania"]
      assert Accounts.sector_label(head) == "Capitania"
      assert Accounts.sectors_of(member) == ["Software"]
      assert head.id in Enum.map(Accounts.list_users_in("Capitania"), & &1.id)
      assert head.id in Enum.map(Accounts.list_users_in("Software"), & &1.id)
    end

    test "list_manageable_users: capitão vê todos menos ele; chefe só membros do setor", %{
      captain: captain,
      head: head,
      member: member
    } do
      other = user_fixture(%{role: :member, sector: "Mecânica"})

      ids = captain |> Accounts.list_manageable_users() |> Enum.map(& &1.id)
      assert member.id in ids and other.id in ids and head.id in ids
      refute captain.id in ids

      assert [%User{id: id}] = Accounts.list_manageable_users(head)
      assert id == member.id
      assert Accounts.list_manageable_users(member) == []
    end
  end

  describe "change_position_by/3" do
    test "promove para um cargo vago, troca de setor e volta a membro", ctx do
      change = &Accounts.change_position_by(ctx.captain, &1, &2)

      {:ok, user, []} = change.(ctx.member, %{"sector" => "Capitania", "captaincy" => "Gestão"})
      assert %User{role: :sector_head, sector: "Gestão"} = user
      assert Accounts.position_params(user) == %{"sector" => "Capitania", "captaincy" => "Gestão"}

      {:ok, user, []} =
        change.(user, %{"sector" => "Hardware", "name" => "X", "role" => "captain"})

      assert %User{role: :member, sector: "Hardware"} = user
      assert user.name == ctx.member.name

      assert {:error, %Ecto.Changeset{}} = change.(user, %{"sector" => "Capitania"})
      assert {:error, %Ecto.Changeset{}} = change.(user, %{"sector" => "Marketing"})
    end

    test "só há um capitão por setor: quem estava no cargo vira membro do setor", ctx do
      attrs = %{"sector" => "Capitania", "captaincy" => "Software"}
      assert {:ok, user, [replaced]} = Accounts.change_position_by(ctx.captain, ctx.member, attrs)
      assert %User{role: :sector_head, sector: "Software"} = user
      assert replaced.id == ctx.head.id
      assert %User{role: :member, sector: "Software"} = Accounts.get_user(ctx.head.id)

      # salvar de novo o mesmo cargo não tira ninguém
      assert {:ok, _, []} = Accounts.change_position_by(ctx.captain, user, attrs)
    end

    test "o capitão geral passa o cargo e fica no setor que escolheu", ctx do
      attrs = %{
        "sector" => "Capitania",
        "captaincy" => "Capitania",
        "outgoing_sector" => "Gestão"
      }

      for sector <- [nil, "Capitania", "Marketing"] do
        wrong = Map.put(attrs, "outgoing_sector", sector)
        assert {:error, changeset} = Accounts.change_position_by(ctx.captain, ctx.head, wrong)
        assert %{outgoing_sector: [_]} = errors_on(changeset)
      end

      assert {:ok, user, [replaced]} = Accounts.change_position_by(ctx.captain, ctx.head, attrs)
      assert %User{role: :captain, sector: "Capitania"} = user
      assert %User{role: :member, sector: "Gestão"} = replaced
      assert replaced.id == ctx.captain.id

      # quem saiu já não manda, mesmo com uma tela antiga aberta
      assert {:error, :forbidden} = Accounts.change_position_by(ctx.captain, ctx.member, attrs)
      assert [%{holder: %{id: id}} | _] = Accounts.list_captaincies()
      assert id == ctx.head.id
    end

    test "não passa o cargo de capitão geral para quem nunca entrou no site", ctx do
      {:ok, newcomer, _temp} = Accounts.create_user_by(ctx.captain, new_attrs())

      attrs = %{
        "sector" => "Capitania",
        "captaincy" => "Capitania",
        "outgoing_sector" => "Gestão"
      }

      assert {:error, changeset} = Accounts.change_position_by(ctx.captain, newcomer, attrs)
      assert %{role: [message]} = errors_on(changeset)
      assert message =~ "precisa entrar no site"
      assert Accounts.get_user(ctx.captain.id).role == :captain
    end

    test "mais ninguém troca cargos, e o capitão geral não troca o próprio", ctx do
      attrs = %{"sector" => "Capitania", "captaincy" => "Capitania"}

      for {actor, target} <- [
            {ctx.head, ctx.member},
            {ctx.member, ctx.member},
            {ctx.member, ctx.head},
            {ctx.captain, ctx.captain}
          ],
          do: assert({:error, :forbidden} = Accounts.change_position_by(actor, target, attrs))
    end
  end

  describe "reset_password_by/2" do
    test "gera nova senha provisória e invalida a antiga", %{head: head, member: member} do
      assert {:ok, user, temp} = Accounts.reset_password_by(head, member)
      assert user.must_change_password
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(member.email, temp)

      assert {:error, _} =
               Accounts.authenticate_by_email_and_pass(member.email, valid_user_password())
    end

    test "chefe de outro setor não pode", %{member: member} do
      other_head = user_fixture(%{role: :sector_head, sector: "Mecânica"})
      assert {:error, :forbidden} = Accounts.reset_password_by(other_head, member)
    end

    test "ninguém redefine a própria senha por aqui", %{captain: captain} do
      assert {:error, :forbidden} = Accounts.reset_password_by(captain, captain)
    end

    test "membro não redefine a de ninguém", %{member: member, head: head} do
      assert {:error, :forbidden} = Accounts.reset_password_by(member, head)
    end
  end

  describe "deactivate_user_by/3" do
    test "a pessoa não entra mais e sai da lista de quem está na equipe", ctx do
      gone = user_fixture(%{name: "Lia Prado", sector: "Software"})
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(gone.email, "12345678")

      assert {:ok, _} = Accounts.deactivate_user_by(ctx.captain, gone, "Lia Prado")

      assert {:error, :unauthorized} =
               Accounts.authenticate_by_email_and_pass(gone.email, "12345678")

      refute gone.id in Enum.map(Accounts.list_users(), & &1.id)
      refute gone.id in Enum.map(Accounts.list_users_in("Software"), & &1.id)
      refute gone.id in Enum.map(Accounts.list_manageable_users(ctx.head), & &1.id)
      assert ["Lia Prado"] = Enum.map(Accounts.list_deactivated_users(ctx.head), & &1.name)
    end

    test "pede o nome de usuário; maiúsculas, acentos e espaços a mais não importam", ctx do
      user = user_fixture(%{name: "Antônio José Prado"})
      {:ok, user} = Accounts.update_profile(user, %{"display_name" => "Tônio Prado"})

      for wrong <- ["", "Tônio", "Antônio José Prado", "TônioPrado", nil, %{"a" => "b"}] do
        assert {:error, :wrong_name} = Accounts.deactivate_user_by(ctx.captain, user, wrong)
      end

      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(user.email, "12345678")
      assert {:ok, _} = Accounts.deactivate_user_by(ctx.captain, user, "  tonio   PRADO ")
    end

    test "o cargo de quem sai fica vago para outra pessoa", ctx do
      {:ok, _} = Accounts.deactivate_user_by(ctx.captain, ctx.head, ctx.head.name)

      attrs = new_attrs(%{"sector" => "Capitania", "captaincy" => "Software"})
      assert {:ok, %User{role: :sector_head}, _} = Accounts.create_user_by(ctx.captain, attrs)
    end

    test "o capitão geral desativa qualquer um; o de setor, só membros do seu setor", ctx do
      outsider = user_fixture(%{sector: "Mecânica"})
      other_head = user_fixture(%{role: :sector_head, sector: "Mecânica"})
      deactivate = fn actor, target -> Accounts.deactivate_user_by(actor, target, target.name) end

      for {actor, target} <- [
            {ctx.captain, ctx.captain},
            {ctx.head, ctx.captain},
            {ctx.head, ctx.head},
            {ctx.head, other_head},
            {ctx.head, outsider},
            {ctx.member, outsider},
            {ctx.member, ctx.member}
          ] do
        assert {:error, :forbidden} = deactivate.(actor, target)
      end

      assert {:ok, _} = deactivate.(ctx.head, ctx.member)
      assert {:ok, _} = deactivate.(ctx.captain, other_head)
    end

    test "vale o cargo do banco, não o da tela aberta", ctx do
      # deixou de ser capitão depois de abrir a página
      ctx.head |> Ecto.Changeset.change(role: :member) |> Repo.update!()

      assert {:error, :forbidden} =
               Accounts.deactivate_user_by(ctx.head, ctx.member, ctx.member.name)
    end

    test "conta desativada não ganha senha nova nem cargo, e não se desativa de novo", ctx do
      {:ok, gone} = Accounts.deactivate_user_by(ctx.captain, ctx.member, ctx.member.name)

      assert {:error, :forbidden} = Accounts.reset_password_by(ctx.captain, gone)
      assert {:error, :forbidden} = Accounts.deactivate_user_by(ctx.captain, gone, gone.name)

      # senão a equipe ficaria com um capitão geral que não consegue entrar
      captain = %{
        "sector" => "Capitania",
        "captaincy" => "Capitania",
        "outgoing_sector" => "Software"
      }

      assert {:error, :forbidden} = Accounts.change_position_by(ctx.captain, gone, captain)
    end
  end

  describe "reactivate_user_by/2" do
    test "quem era capitão volta como membro, com a mesma senha", ctx do
      {:ok, gone} = Accounts.deactivate_user_by(ctx.captain, ctx.head, ctx.head.name)

      assert {:ok, %User{role: :member, sector: "Software"}} =
               Accounts.reactivate_user_by(ctx.captain, gone)

      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(gone.email, "12345678")
      assert Accounts.list_deactivated_users(ctx.captain) == []
    end

    test "só quem poderia desativar, e só conta desativada", ctx do
      outsider = user_fixture(%{sector: "Mecânica"})
      {:ok, outsider} = Accounts.deactivate_user_by(ctx.captain, outsider, outsider.name)

      for actor <- [ctx.head, ctx.member, outsider],
          do: assert({:error, :forbidden} = Accounts.reactivate_user_by(actor, outsider))

      assert {:error, :forbidden} = Accounts.reactivate_user_by(ctx.captain, ctx.member)
    end
  end

  describe "change_password/2" do
    @novo %{"password" => "cafe-com-pao", "password_confirmation" => "cafe-com-pao"}

    test "troca a senha e limpa a marca de provisória", %{captain: captain} do
      {:ok, user, temp} = Accounts.create_user_by(captain, new_attrs())

      assert {:ok, updated} = Accounts.change_password(user, @novo)
      refute updated.must_change_password
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(user.email, "cafe-com-pao")
      assert {:error, _} = Accounts.authenticate_by_email_and_pass(user.email, temp)
    end

    test "mínimo de 8 caracteres", %{member: member} do
      short = %{"password" => "1234567", "password_confirmation" => "1234567"}
      assert {:error, cs} = Accounts.change_password(member, short)
      assert %{password: [_ | _]} = errors_on(cs)
    end

    test "recusa as fáceis de adivinhar e aceita uma frase", %{captain: captain} do
      attrs = Map.merge(new_attrs(), %{"name" => "Íris Gonçalves", "email" => "iris.gon@ufv.br"})
      {:ok, user, _temp} = Accounts.create_user_by(captain, attrs)

      change =
        &Accounts.change_password(user, %{"password" => &1, "password_confirmation" => &1})

      for easy <- [
            "12345678",
            "ufvision2026",
            "UFVision@123",
            "Senha12345",
            "Mecânica2026",
            "irisgoncalves",
            "Gonçalves#1",
            "iris.gon2026",
            "qwerty123",
            "aaaaaaaa",
            "24122026"
          ] do
        assert {:error, cs} = change.(easy)
        assert %{password: ["é fácil de adivinhar" <> _]} = errors_on(cs), easy
      end

      for good <- ["cafe-com-pao", "tR7!kq9Zpw", "chuva na serra"] do
        assert {:ok, _} = change.(good)
      end
    end

    test "confirmação precisa bater", %{member: member} do
      bad = %{"password" => "cafe-com-pao", "password_confirmation" => "pao-com-cafe"}
      assert {:error, cs} = Accounts.change_password(member, bad)
      assert %{password_confirmation: ["as senhas não conferem"]} = errors_on(cs)
    end

    test "sem confirmação é recusado", %{member: member} do
      assert {:error, _} = Accounts.change_password(member, %{"password" => "cafe-com-pao"})
    end

    test "a nova não pode ser igual à atual", %{member: member} do
      {:ok, member} = Accounts.change_password(member, @novo)

      # do banco, como no site: sem isso a senha ainda estaria em memória
      assert {:error, cs} = Accounts.change_password(Repo.reload!(member), @novo)
      assert %{password: ["a nova senha deve ser diferente da atual"]} = errors_on(cs)
    end

    test "quem repete uma senha atual fácil vê só um aviso; se trocar por outra fácil, o motivo" do
      # do banco, como no site: a conta recém-criada ainda teria a senha em memória
      user = Repo.reload!(user_fixture(%{password: "12345678"}))

      change =
        &Accounts.change_password(user, %{password: &1, password_confirmation: &1})

      assert {:error, repeated} = change.("12345678")
      assert errors_on(repeated) == %{password: ["a nova senha deve ser diferente da atual"]}

      assert {:error, easy} = change.("87654321")
      assert %{password: ["é fácil de adivinhar" <> _]} = errors_on(easy)
    end
  end
end

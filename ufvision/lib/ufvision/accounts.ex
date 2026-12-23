defmodule Ufvision.Accounts do
  @moduledoc """
  Contexto de contas: cadastro, busca, autenticação e permissões por cargo.

  O resto da aplicação (controllers, plugs, templates) conversa SÓ com este
  módulo, nunca direto com o `Repo`. Assim as regras de negócio ficam num único
  lugar e podem ser reaproveitadas por uma API JSON ou por scripts no futuro.
  """
  import Ecto.Query, warn: false

  alias Ufvision.Repo
  alias Ufvision.Accounts.{Photo, Sector, User}

  @profile_fields ["name", "email", "sector", "registration_number"]

  # Setor dos capitães: o geral e o de cada setor.
  @captaincy "Capitania"

  # Escolhido no lugar do setor nos formulários: o orientador não tem setor.
  @advisor "Orientador"

  # ----------------------------------------------------------------- Consultas

  @doc "Quem está na equipe: só as contas ativas."
  def list_users, do: Repo.all(from u in User, where: is_nil(u.deactivated_at), order_by: u.name)

  @doc "Quem já saiu da equipe (contas desativadas), para o histórico."
  def list_former_users,
    do: Repo.all(from u in User, where: not is_nil(u.deactivated_at), order_by: u.name)

  @doc "Quem bate ponto, recebe tarefas e entra nas médias: a equipe, sem os orientadores."
  def list_participants, do: Enum.reject(list_users(), &(&1.role == :advisor))

  @doc "Retorna o usuário ou `nil`."
  def get_user(id), do: Repo.get(User, id)

  @doc "Retorna o usuário ou levanta `Ecto.NoResultsError`."
  def get_user!(id), do: Repo.get!(User, id)

  @doc "Ex.: `get_user_by(email: \"capitao@ufvision.com\")`."
  def get_user_by(params), do: Repo.get_by(User, params)

  # ------------------------------------------------------------------ Cadastro

  def change_registration(%User{} = user, attrs \\ %{}) do
    User.registration_changeset(user, attrs)
  end

  def register_user(attrs) do
    %User{}
    |> User.registration_changeset(attrs)
    |> Repo.insert()
  end

  # ------------------------------------------------------------ Autenticação

  @doc """
  Confere e-mail e senha.

  Retorna `{:ok, user}`, `{:error, :unauthorized}` (senha errada ou conta desativada) ou
  `{:error, :not_found}` (e-mail inexistente). O chamador NÃO deve mostrar a
  diferença entre os dois erros ao usuário (evita descobrir quais e-mails existem).

  Quando o e-mail não existe, rodamos `Pbkdf2.no_user_verify/0` para gastar o
  mesmo tempo de um hash real e impedir *timing attacks* (slide 38-39 da 4.4).
  """
  def authenticate_by_email_and_pass(email, given_pass)
      when is_binary(email) and is_binary(given_pass) do
    user = get_user_by(email: normalize_email(email))

    cond do
      user && Pbkdf2.verify_pass(given_pass, user.password_hash) && active?(user) ->
        {:ok, user}

      user ->
        {:error, :unauthorized}

      true ->
        Pbkdf2.no_user_verify()
        {:error, :not_found}
    end
  end

  # Parâmetros malformados (ex.: alguém forjou o formulário enviando um mapa).
  def authenticate_by_email_and_pass(_email, _given_pass) do
    Pbkdf2.no_user_verify()
    {:error, :unauthorized}
  end

  # ------------------------------------------------------ Cargos e permissões
  # Equivalente ao UFV.CARGOS do front-end original, agora no servidor.

  def role_label(%User{role: :captain}), do: "Capitão Geral"
  def role_label(%User{role: :sector_head, sector: sector}), do: "Capitão #{sector}"
  def role_label(%User{role: :member}), do: "Membro"
  def role_label(%User{role: :advisor}), do: @advisor

  @doc "Nome do setor que reúne os capitães."
  def captaincy, do: @captaincy

  @doc "O que os formulários mandam em `\"sector\"` para o cargo de orientador."
  def advisor, do: @advisor

  @doc """
  Setores de que a pessoa participa, o principal primeiro. O capitão de um setor
  guarda em `sector` o setor que comanda, e também faz parte da Capitania.
  """
  def sectors_of(%User{role: :sector_head, sector: sector}), do: Enum.uniq([sector, @captaincy])
  def sectors_of(%User{role: :advisor}), do: []
  def sectors_of(%User{sector: sector}), do: [sector]

  @doc "Setor mostrado nas telas: o de todo capitão é a Capitania; o do orientador, `nil`."
  def sector_label(%User{role: :sector_head}), do: @captaincy
  def sector_label(%User{sector: sector}), do: sector

  @doc ~S|"Membro (Software)"; do orientador, só "Orientador".|
  def position_label(%User{role: :advisor} = user), do: role_label(user)
  def position_label(%User{} = user), do: "#{role_label(user)} (#{sector_label(user)})"

  @doc "Capitães (geral e de setor) e orientadores veem horas e faltas de todos."
  def can_view_all?(%User{role: role}), do: role in [:captain, :sector_head, :advisor]

  @doc """
  Quem pode corrigir/criar registros de ponto de `target`:

    * o capitão, de qualquer membro;
    * o capitão de setor, apenas de MEMBROS do próprio setor;
    * ninguém mexe no próprio ponto (nem o capitão), para a correção sempre
      passar por outra pessoa.
  """
  def can_manage_hours?(editor, target), do: can_manage_user?(editor, target)

  @doc """
  Mesma regra de `can_manage_hours?/2`, vale para redefinir a senha de alguém:
  capitão (qualquer um), capitão de setor (membros do próprio setor), nunca a si mesmo
  (a própria senha se troca em `change_password/2`).
  """
  def can_manage_user?(%User{id: id}, %User{id: id}), do: false
  def can_manage_user?(%User{role: :captain}, %User{}), do: true

  def can_manage_user?(%User{role: :sector_head, sector: sector}, %User{
        role: :member,
        sector: sector
      }),
      do: true

  def can_manage_user?(_actor, _target), do: false

  @doc "`false` para quem saiu da equipe."
  def active?(%User{deactivated_at: deactivated_at}), do: is_nil(deactivated_at)

  # ------------------------------------------------- Cadastro feito pela chefia

  @doc "Só os capitães criam contas (não existe cadastro público)."
  def can_create_users?(%User{role: role}), do: role in [:captain, :sector_head]
  def can_create_users?(_other), do: false

  @doc """
  Contas ativas que `actor` pode gerenciar (para a tela de membros), por setor e nome,
  com os orientadores no fim.
  """
  def list_manageable_users(%User{} = actor) do
    list_users()
    |> Enum.filter(&can_manage_user?(actor, &1))
    |> Enum.sort_by(&{&1.role == :advisor, &1.sector})
  end

  @doc "Contas desativadas que `actor` pode reativar."
  def list_deactivated_users(%User{} = actor),
    do: Enum.filter(list_former_users(), &can_manage_user?(actor, &1))

  @doc "Setores da equipe, em ordem alfabética."
  def list_sectors, do: Repo.all(from s in Sector, order_by: s.name)

  @doc "Setores pelo nome, que é o que `user.sector` guarda."
  def sectors_by_name, do: Map.new(list_sectors(), &{&1.name, &1})

  @doc "Pessoas do setor (ex.: possíveis responsáveis por uma tarefa)."
  def list_users_in(sector) do
    Enum.filter(list_users(), &(sector in sectors_of(&1)))
  end

  @doc """
  Cria uma conta nova em nome de `creator`. Retorna `{:ok, user, senha_provisória}`,
  `{:error, :forbidden}` ou `{:error, changeset}`.

  A senha é gerada pelo servidor (a chefia nunca escolhe a senha de ninguém) e a
  conta nasce com `must_change_password`.

  O capitão geral escolhe um dos setores existentes. Na Capitania, `"captaincy"`
  diz o cargo: `"Capitania"` é o capitão geral, e o nome de outro setor, o capitão
  dele, e o cargo precisa estar vago. Nos demais setores, a conta é sempre de membro. No lugar
  do setor, `"Orientador"` cria um orientador. O capitão de setor só cria
  MEMBRO do PRÓPRIO setor, não importa o que o formulário envie.
  """
  def create_user_by(%User{} = creator, attrs) when is_map(attrs) do
    if can_create_users?(creator) do
      temp_password = generate_temp_password()

      attrs =
        attrs
        |> Map.new(fn {key, value} -> {to_string(key), value} end)
        |> then(&Map.merge(Map.take(&1, @profile_fields), position(&1, creator)))
        |> Map.put("password", temp_password)

      Repo.transaction(fn ->
        lock_positions()

        %User{}
        |> User.registration_changeset(attrs)
        |> Ecto.Changeset.put_change(:must_change_password, true)
        |> validate_vacant()
        |> Repo.insert()
        |> case do
          {:ok, user} -> user
          {:error, changeset} -> Repo.rollback(changeset)
        end
      end)
      |> case do
        {:ok, user} -> {:ok, user, temp_password}
        {:error, changeset} -> {:error, changeset}
      end
    else
      {:error, :forbidden}
    end
  end

  # Conta nova só entra em cargo vago; substituir é em `change_position_by/3`.
  defp validate_vacant(changeset) do
    role = Ecto.Changeset.get_field(changeset, :role)

    case role && holders(role, Ecto.Changeset.get_field(changeset, :sector)) do
      [holder | _] ->
        message = "#{holder.name} já é #{role_label(holder)}"
        Ecto.Changeset.add_error(changeset, :role, message)

      _ ->
        changeset
    end
  end

  # ---------------------------------------------------- Cargos da Capitania
  # Só existe UM capitão geral e UM capitão por setor. Toda mudança de cargo passa
  # por uma trava única no banco, então vale até com duas ao mesmo tempo.

  @doc """
  Cargos da Capitania, o geral primeiro: `%{sector: _, label: _, holder: user | nil}`.
  `sector` é o valor de `"captaincy"` nos formulários.
  """
  def list_captaincies do
    general = %{sector: @captaincy, label: "Capitão Geral", holder: List.first(holders(:captain))}

    [
      general
      | for %{name: name} <- list_sectors(), name != @captaincy do
          holder = List.first(holders(:sector_head, name))
          %{sector: name, label: "Capitão #{name}", holder: holder}
        end
    ]
  end

  defp holders(role, sector \\ nil)
  defp holders(role, _sector) when role in [:member, :advisor], do: []

  defp holders(:captain, _sector),
    do: Repo.all(from u in User, where: u.role == :captain, order_by: u.id)

  defp holders(:sector_head, sector) do
    Repo.all(
      from u in User, where: u.role == :sector_head and u.sector == ^sector, order_by: u.id
    )
  end

  defp lock_positions,
    do: Repo.query!("SELECT pg_advisory_xact_lock(hashtext('ufvision.positions'))")

  # Quem estava no cargo de `user` vira membro: do setor que comandava ou, no caso
  # do capitão geral, de `next_sector`.
  defp replace_holders(%User{} = user, next_sector) do
    for holder <- holders(user.role, user.sector), holder.id != user.id do
      holder
      |> Ecto.Changeset.change(role: :member, sector: next_sector || holder.sector)
      |> Repo.update!()
    end
  end

  @doc """
  Troca o setor e o cargo de `target`, com a mesma escolha do cadastro (`"sector"`
  e, na Capitania, `"captaincy"`). Só o capitão geral, e nunca o próprio cargo.

  Se o cargo já é de alguém, é uma SUBSTITUIÇÃO: quem sai vira membro na mesma
  operação. Para passar o cargo de capitão geral, `"outgoing_sector"` é o setor em
  que quem sai vai ficar, e `target` precisa já ter entrado no site (senão a equipe
  poderia ficar sem ninguém com acesso).

  Retorna `{:ok, user, substituídos}`, `{:error, :forbidden}` ou `{:error, changeset}`.
  """
  def change_position_by(%User{} = actor, %User{} = target, attrs) do
    Repo.transaction(fn ->
      lock_positions()
      # O cargo de quem pede pode ter mudado enquanto a trava estava com outra pessoa.
      [actor, target] = for user <- [actor, target], do: get_user!(user.id)
      if !can_change_position?(actor, target), do: Repo.rollback(:forbidden)

      changeset =
        target
        |> User.changeset(Map.merge(Map.take(attrs, ["sector"]), position(attrs, actor)))
        |> validate_handover(attrs["outgoing_sector"])

      case Repo.update(changeset) do
        {:ok, %User{role: :captain} = user} ->
          {user, replace_holders(user, attrs["outgoing_sector"])}

        {:ok, user} ->
          {user, replace_holders(user, nil)}

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
    |> case do
      {:ok, {user, replaced}} -> {:ok, user, replaced}
      {:error, reason} -> {:error, reason}
    end
  end

  defp validate_handover(changeset, next_sector) do
    sectors = for %{name: name} <- list_sectors(), name != @captaincy, do: name

    cond do
      Ecto.Changeset.get_field(changeset, :role) != :captain ->
        changeset

      changeset.data.must_change_password ->
        Ecto.Changeset.add_error(
          changeset,
          :role,
          "a pessoa precisa entrar no site e criar a própria senha antes de ser Capitão Geral"
        )

      next_sector not in sectors ->
        Ecto.Changeset.add_error(
          changeset,
          :outgoing_sector,
          "escolha em que setor você vai ficar"
        )

      true ->
        changeset
    end
  end

  @doc """
  Cria o capitão geral a partir da configuração do servidor (`Ufvision.Release`).
  Serve para a primeira conta e para recuperar o acesso: se já houver um capitão
  geral, ele vira membro.
  """
  def register_captain(attrs) do
    Repo.transaction(fn ->
      lock_positions()

      %User{}
      |> User.registration_changeset(Map.put(attrs, :role, :captain))
      |> Ecto.Changeset.put_change(:must_change_password, true)
      |> Repo.insert()
      |> case do
        {:ok, user} ->
          replace_holders(user, nil)
          user

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  def can_change_position?(%User{role: role} = actor, %User{} = target),
    do: role == :captain and active?(target) and can_manage_user?(actor, target)

  @doc "Setor e cargo atuais, no formato do formulário."
  def position_params(%User{role: :captain}),
    do: %{"sector" => @captaincy, "captaincy" => @captaincy}

  def position_params(%User{role: :sector_head, sector: sector}),
    do: %{"sector" => @captaincy, "captaincy" => sector}

  def position_params(%User{role: :advisor}), do: %{"sector" => @advisor}
  def position_params(%User{sector: sector}), do: %{"sector" => sector}

  # Cargo (e setor) da conta, conforme quem decide.
  defp position(_attrs, %User{role: :sector_head, sector: sector}),
    do: %{"role" => "member", "sector" => sector}

  defp position(%{"sector" => @advisor}, %User{role: :captain}),
    do: %{"role" => "advisor", "sector" => nil}

  defp position(%{"sector" => @captaincy} = attrs, %User{role: :captain}) do
    case attrs["captaincy"] do
      @captaincy ->
        %{"role" => "captain"}

      sector when is_binary(sector) and sector != "" ->
        %{"role" => "sector_head", "sector" => sector}

      _missing ->
        %{"role" => nil}
    end
  end

  defp position(_attrs, %User{role: :captain}), do: %{"role" => "member"}

  @doc """
  Redefine a senha de `target` para uma nova senha provisória (membro que
  esqueceu a senha; não há e-mail de recuperação). A senha antiga deixa de valer
  e a pessoa precisa trocar no próximo acesso.
  """
  def reset_password_by(%User{} = actor, %User{} = target) do
    if active?(target) and can_manage_user?(actor, target) do
      temp_password = generate_temp_password()

      target
      |> User.password_changeset(%{password: temp_password})
      |> Ecto.Changeset.put_change(:must_change_password, true)
      |> Repo.update()
      |> case do
        {:ok, user} -> {:ok, user, temp_password}
        {:error, changeset} -> {:error, changeset}
      end
    else
      {:error, :forbidden}
    end
  end

  # ------------------------------------------------------- Quem sai da equipe

  def can_deactivate?(%User{} = actor, %User{} = target),
    do: active?(target) and can_manage_user?(actor, target)

  @doc """
  Desativa a conta de quem saiu da equipe: não entra mais no site e some das listas
  do dia a dia, mas as horas, faltas e tarefas ficam. Um cargo que a pessoa tivesse
  fica vago. Mesma permissão de redefinir a senha.

  `confirmation` é o nome de usuário da pessoa, digitado por quem desativa;
  maiúsculas, acentos e espaços a mais não importam.

  Retorna `{:ok, user}`, `{:error, :forbidden}` ou `{:error, :wrong_name}`.
  """
  def deactivate_user_by(%User{} = actor, %User{} = target, confirmation) do
    Repo.transaction(fn ->
      lock_positions()
      # Os cargos podem ter mudado enquanto a trava estava com outra pessoa.
      [actor, target] = for user <- [actor, target], do: get_user!(user.id)

      cond do
        not can_deactivate?(actor, target) ->
          Repo.rollback(:forbidden)

        not same_name?(confirmation, display_name(target)) ->
          Repo.rollback(:wrong_name)

        true ->
          # Quem tinha um cargo sai como membro; o orientador não ocupa vaga de ninguém.
          role = if target.role == :advisor, do: :advisor, else: :member

          target
          |> Ecto.Changeset.change(role: role, deactivated_at: DateTime.utc_now(:second))
          |> Repo.update!()
      end
    end)
  end

  defp same_name?(typed, name) when is_binary(typed),
    do: typed |> User.plain() |> String.split() == name |> User.plain() |> String.split()

  defp same_name?(_typed, _name), do: false

  @doc "Desfaz `deactivate_user_by/3`: a pessoa volta como membro do setor (ou orientador), com a mesma senha."
  def reactivate_user_by(%User{} = actor, %User{} = target) do
    if not active?(target) and can_manage_user?(actor, target),
      do: target |> Ecto.Changeset.change(deactivated_at: nil) |> Repo.update(),
      else: {:error, :forbidden}
  end

  @doc "Senha provisória legível (sem 0/1/O/I): 10 caracteres aleatórios."
  def generate_temp_password do
    alphabet = ~c"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

    for <<byte <- :crypto.strong_rand_bytes(10)>>, into: "" do
      <<Enum.at(alphabet, rem(byte, length(alphabet)))>>
    end
  end

  # ------------------------------------------------------------ Troca de senha

  @doc """
  Troca a PRÓPRIA senha, digitada duas vezes. Não pede a atual: quem já entrou e a
  esqueceu cria outra por aqui. A nova não pode ser igual à atual. Limpa
  `must_change_password`.

  Retorna `{:ok, user}` ou `{:error, changeset}`.
  """
  def change_password(%User{} = user, attrs) do
    changeset = User.password_changeset(user, attrs, confirmation: true)
    password = Ecto.Changeset.get_field(changeset, :password)

    cond do
      is_binary(password) and Pbkdf2.verify_pass(password, user.password_hash) ->
        # Só este aviso: outro defeito da mesma senha não importa, ela já não serve.
        changeset = %{changeset | errors: Keyword.delete(changeset.errors, :password)}
        {:error, fail(changeset, :password, "a nova senha deve ser diferente da atual")}

      not changeset.valid? ->
        {:error, %{changeset | action: :update}}

      true ->
        changeset |> Ecto.Changeset.put_change(:must_change_password, false) |> Repo.update()
    end
  end

  # ---------------------------------------------------- Minha conta

  @doc "Nome para mostrar no dia a dia; listas oficiais (horas, faltas, membros) usam `name`."
  def display_name(%User{} = user), do: user.display_name || user.name

  def change_profile(%User{} = user, attrs \\ %{}), do: User.profile_changeset(user, attrs)

  @doc "A pessoa edita os próprios dados. `photo` é o conteúdo da imagem nova, ou `nil`."
  def update_profile(%User{} = user, attrs, photo \\ nil) do
    changeset = User.profile_changeset(user, attrs)

    case photo && Photo.build(user.id, photo) do
      nil ->
        Repo.update(changeset)

      {:ok, photo, version} ->
        Repo.transaction(fn ->
          Repo.insert!(photo, on_conflict: :replace_all, conflict_target: :user_id)

          case changeset |> Ecto.Changeset.put_change(:photo_version, version) |> Repo.update() do
            {:ok, user} -> user
            {:error, changeset} -> Repo.rollback(changeset)
          end
        end)

      {:error, message} ->
        {:error, fail(changeset, :photo, message)}
    end
  end

  def remove_photo(%User{} = user) do
    Repo.transaction(fn ->
      Repo.delete_all(from p in Photo, where: p.user_id == ^user.id)
      user |> Ecto.Changeset.change(photo_version: nil) |> Repo.update!()
    end)
  end

  def get_photo(user_id), do: Repo.get(Photo, user_id)

  defp fail(changeset, field, message) do
    %{Ecto.Changeset.add_error(changeset, field, message) | action: :update}
  end

  defp normalize_email(email), do: email |> String.trim() |> String.downcase()
end

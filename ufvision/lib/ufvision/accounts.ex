defmodule Ufvision.Accounts do
  @moduledoc """
  Contexto de contas: cadastro, busca, autenticação e permissões por cargo.

  O resto da aplicação (controllers, plugs, templates) conversa SÓ com este
  módulo, nunca direto com o `Repo`. Assim as regras de negócio ficam num único
  lugar e podem ser reaproveitadas por uma API JSON ou por scripts no futuro.
  """
  import Ecto.Query, warn: false

  alias Ufvision.Repo
  alias Ufvision.Accounts.{Sector, User}

  @profile_fields ["name", "email", "role", "sector"]

  # ----------------------------------------------------------------- Consultas

  def list_users do
    Repo.all(from u in User, order_by: u.name)
  end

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

  Retorna `{:ok, user}`, `{:error, :unauthorized}` (senha errada) ou
  `{:error, :not_found}` (e-mail inexistente). O chamador NÃO deve mostrar a
  diferença entre os dois erros ao usuário (evita descobrir quais e-mails existem).

  Quando o e-mail não existe, rodamos `Pbkdf2.no_user_verify/0` para gastar o
  mesmo tempo de um hash real e impedir *timing attacks* (slide 38-39 da 4.4).
  """
  def authenticate_by_email_and_pass(email, given_pass)
      when is_binary(email) and is_binary(given_pass) do
    user = get_user_by(email: normalize_email(email))

    cond do
      user && Pbkdf2.verify_pass(given_pass, user.password_hash) ->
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

  def role_label(:captain), do: "Capitão"
  def role_label(:sector_head), do: "Chefe de Setor"
  def role_label(:member), do: "Membro"

  @doc "Capitão e chefes de setor veem horas e faltas de todos os membros."
  def can_view_all?(%User{role: role}), do: role in [:captain, :sector_head]

  @doc """
  Quem pode corrigir/criar registros de ponto de `target`:

    * o capitão, de qualquer membro;
    * o chefe de setor, apenas de MEMBROS do próprio setor;
    * ninguém mexe no próprio ponto (nem o capitão), para a correção sempre
      passar por outra pessoa.
  """
  def can_manage_hours?(editor, target), do: can_manage_user?(editor, target)

  @doc """
  Mesma regra de `can_manage_hours?/2`, vale para redefinir a senha de alguém:
  capitão (qualquer um), chefe de setor (membros do próprio setor), nunca a si mesmo
  (a própria senha se troca em `change_password/3`).
  """
  def can_manage_user?(%User{id: id}, %User{id: id}), do: false
  def can_manage_user?(%User{role: :captain}, %User{}), do: true

  def can_manage_user?(%User{role: :sector_head, sector: sector}, %User{
        role: :member,
        sector: sector
      }),
      do: true

  def can_manage_user?(_actor, _target), do: false

  @doc "Quem pode abrir a tela com o QR Code do ponto na sede."
  def can_show_qr?(%User{role: role}), do: role in [:captain, :sector_head]

  # ------------------------------------------------- Cadastro feito pela chefia

  @doc "Só capitão e chefes de setor criam contas (não existe cadastro público)."
  def can_create_users?(%User{role: role}), do: role in [:captain, :sector_head]
  def can_create_users?(_other), do: false

  @doc "Cargos que `creator` pode atribuir: o capitão, todos; o chefe, só membro."
  def creatable_roles(%User{role: :captain}), do: [:captain, :sector_head, :member]
  def creatable_roles(%User{role: :sector_head}), do: [:member]
  def creatable_roles(_other), do: []

  @doc "Usuários que `actor` pode gerenciar (para a tela de membros)."
  def list_manageable_users(%User{role: :captain, id: id}) do
    Repo.all(from u in User, where: u.id != ^id, order_by: [u.sector, u.name])
  end

  def list_manageable_users(%User{role: :sector_head, sector: sector}) do
    Repo.all(from u in User, where: u.role == :member and u.sector == ^sector, order_by: u.name)
  end

  def list_manageable_users(_other), do: []

  @doc "Setores da equipe, em ordem alfabética."
  def list_sectors, do: Repo.all(from s in Sector, order_by: s.name)

  @doc "Pessoas do setor (ex.: possíveis responsáveis por uma tarefa)."
  def list_users_in(sector) do
    Repo.all(from u in User, where: u.sector == ^sector, order_by: u.name)
  end

  @doc """
  Cria uma conta nova em nome de `creator`. Retorna `{:ok, user, senha_provisória}`,
  `{:error, :forbidden}` ou `{:error, changeset}`.

  A senha é gerada pelo servidor (a chefia nunca escolhe a senha de ninguém) e a
  conta nasce com `must_change_password`. Quem NÃO é capitão não escolhe cargo
  nem setor: o chefe de setor só cria MEMBRO do PRÓPRIO setor, não importa o que
  o formulário envie.
  """
  def create_user_by(%User{} = creator, attrs) when is_map(attrs) do
    if can_create_users?(creator) do
      temp_password = generate_temp_password()

      attrs =
        attrs
        |> Map.new(fn {key, value} -> {to_string(key), value} end)
        |> Map.take(@profile_fields)
        |> restrict_profile(creator)
        |> Map.put("password", temp_password)

      %User{}
      |> User.registration_changeset(attrs)
      |> Ecto.Changeset.put_change(:must_change_password, true)
      |> Repo.insert()
      |> case do
        {:ok, user} -> {:ok, user, temp_password}
        {:error, changeset} -> {:error, changeset}
      end
    else
      {:error, :forbidden}
    end
  end

  defp restrict_profile(attrs, %User{role: :captain}), do: Map.put_new(attrs, "role", "member")

  defp restrict_profile(attrs, %User{role: :sector_head, sector: sector}),
    do: Map.merge(attrs, %{"role" => "member", "sector" => sector})

  @doc """
  Redefine a senha de `target` para uma nova senha provisória (membro que
  esqueceu a senha; não há e-mail de recuperação). A senha antiga deixa de valer
  e a pessoa precisa trocar no próximo acesso.
  """
  def reset_password_by(%User{} = actor, %User{} = target) do
    if can_manage_user?(actor, target) do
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

  @doc "Senha provisória legível (sem 0/1/O/I): 10 caracteres aleatórios."
  def generate_temp_password do
    alphabet = ~c"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

    for <<byte <- :crypto.strong_rand_bytes(10)>>, into: "" do
      <<Enum.at(alphabet, rem(byte, length(alphabet)))>>
    end
  end

  # ------------------------------------------------------------ Troca de senha

  @doc """
  Troca a PRÓPRIA senha. Exige a senha atual e a confirmação da nova; a nova
  precisa ter 8+ caracteres e ser diferente da atual. Limpa `must_change_password`.

  Retorna `{:ok, user}` ou `{:error, changeset}`.
  """
  def change_password(%User{} = user, current_password, attrs) do
    changeset = User.password_changeset(user, attrs, confirmation: true)

    current_ok? =
      is_binary(current_password) and Pbkdf2.verify_pass(current_password, user.password_hash)

    cond do
      not current_ok? ->
        {:error, fail(changeset, :current_password, "senha atual incorreta")}

      Ecto.Changeset.get_field(changeset, :password) == current_password ->
        {:error, fail(changeset, :password, "a nova senha deve ser diferente da atual")}

      not changeset.valid? ->
        {:error, %{changeset | action: :update}}

      true ->
        changeset |> Ecto.Changeset.put_change(:must_change_password, false) |> Repo.update()
    end
  end

  defp fail(changeset, field, message) do
    %{Ecto.Changeset.add_error(changeset, field, message) | action: :update}
  end

  defp normalize_email(email), do: email |> String.trim() |> String.downcase()
end

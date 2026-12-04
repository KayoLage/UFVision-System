defmodule Ufvision.Accounts do
  @moduledoc """
  Contexto de contas: cadastro, busca, autenticação e permissões por cargo.

  O resto da aplicação (controllers, plugs, templates) conversa SÓ com este
  módulo, nunca direto com o `Repo`. Assim as regras de negócio ficam num único
  lugar e podem ser reaproveitadas por uma API JSON ou por scripts no futuro.
  """
  import Ecto.Query, warn: false

  alias Ufvision.Repo
  alias Ufvision.Accounts.User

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

  defp normalize_email(email), do: email |> String.trim() |> String.downcase()
end

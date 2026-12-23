defmodule UfvisionWeb.UsuariosController do
  @moduledoc """
  Contas da equipe. NÃO existe cadastro público: só os capitães
  criam contas (e só dentro do que `Accounts` permite: o capitão de setor cria
  membros do próprio setor).

  A senha provisória é gerada pelo servidor e mostrada UMA vez, direto na
  resposta do POST (sem redirect e sem flash, que ficaria legível no cookie), com
  `cache-control: no-store`. Quem recebe é obrigado a trocá-la no primeiro acesso.
  """
  use UfvisionWeb, :controller

  alias Ufvision.Accounts

  plug :require_manager when action in [:index, :new, :create]

  def index(conn, _params) do
    render(conn, :index,
      page_title: "Membros",
      users: Accounts.list_manageable_users(conn.assigns.current_user)
    )
  end

  def new(conn, _params),
    do: render_form(conn, Accounts.change_registration(%Accounts.User{}), %{})

  def create(conn, %{"usuario" => params}) when is_map(params) do
    case Accounts.create_user_by(conn.assigns.current_user, params) do
      {:ok, user, temp_password} ->
        show_credentials(conn, :created, user, temp_password)

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, changeset, params)

      {:error, :forbidden} ->
        forbidden(conn)
    end
  end

  def create(conn, _params), do: redirect(conn, to: ~p"/usuarios/novo")

  def reset_password(conn, %{"id" => raw_id}) do
    actor = conn.assigns.current_user

    with {id, ""} <- Integer.parse(raw_id),
         %Accounts.User{} = target <- Accounts.get_user(id),
         {:ok, user, temp_password} <- Accounts.reset_password_by(actor, target) do
      UfvisionWeb.Auth.disconnect_live(user)
      show_credentials(conn, :reset, user, temp_password)
    else
      # id inválido, inexistente ou sem permissão: mesma resposta para todos
      _ -> forbidden(conn)
    end
  end

  # ---------------------------------------------------------------- Auxiliares

  defp require_manager(conn, _opts) do
    if Accounts.can_create_users?(conn.assigns.current_user) do
      conn
    else
      conn |> forbidden() |> halt()
    end
  end

  # `params` devolve o setor e o cargo escolhidos quando o formulário volta com erro.
  defp render_form(conn, changeset, params) do
    render(conn, :new,
      page_title: "Novo membro",
      changeset: changeset,
      params: params,
      sectors: Accounts.list_sectors()
    )
  end

  defp show_credentials(conn, kind, user, temp_password) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> render(:credentials,
      page_title: if(kind == :created, do: "Conta criada", else: "Senha redefinida"),
      kind: kind,
      user: user,
      temp_password: temp_password
    )
  end

  defp forbidden(conn) do
    conn
    |> put_flash(:error, "Você não tem permissão para esta ação.")
    |> redirect(to: ~p"/ponto")
  end
end

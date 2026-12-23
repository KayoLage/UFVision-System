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

  import UfvisionWeb.TeamComponents, only: [parse_id: 1]

  alias Ufvision.Accounts

  plug :require_manager when action in [:index, :new, :create]

  def index(conn, _params) do
    render(conn, :index,
      page_title: "Membros",
      users: Accounts.list_manageable_users(conn.assigns.current_user),
      deactivated: Accounts.list_deactivated_users(conn.assigns.current_user),
      sectors: Accounts.sectors_by_name()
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

    with %Accounts.User{} = target <- find_target(raw_id),
         {:ok, user, temp_password} <- Accounts.reset_password_by(actor, target) do
      UfvisionWeb.Auth.disconnect_live(user)
      show_credentials(conn, :reset, user, temp_password)
    else
      # id inválido, inexistente ou sem permissão: mesma resposta para todos
      _ -> forbidden(conn)
    end
  end

  def edit_position(conn, %{"id" => raw_id}) do
    case position_target(conn, raw_id) do
      nil -> forbidden(conn)
      target -> render_position(conn, target, Accounts.position_params(target), nil)
    end
  end

  def update_position(conn, %{"id" => raw_id, "usuario" => params}) when is_map(params) do
    with %Accounts.User{} = target <- position_target(conn, raw_id),
         {:ok, user, replaced} <-
           Accounts.change_position_by(conn.assigns.current_user, target, params) do
      # As telas abertas dessas pessoas ainda valem para o cargo antigo.
      Enum.each([user | replaced], &UfvisionWeb.Auth.disconnect_live/1)

      # Quem passou o cargo de capitão geral adiante já não abre a lista de membros.
      left? = Enum.any?(replaced, &(&1.id == conn.assigns.current_user.id))

      conn
      |> put_flash(:info, Enum.map_join([user | replaced], " ", &position_message/1))
      |> redirect(to: if(left?, do: ~p"/ponto", else: ~p"/usuarios"))
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        render_position(conn, changeset.data, params, changeset)

      _ ->
        forbidden(conn)
    end
  end

  def update_position(conn, _params), do: forbidden(conn)

  def confirm_deactivation(conn, %{"id" => raw_id}) do
    case find_target(raw_id, &Accounts.can_deactivate?(conn.assigns.current_user, &1)) do
      nil -> forbidden(conn)
      target -> render_deactivation(conn, target, nil)
    end
  end

  def deactivate(conn, %{"id" => raw_id} = params) do
    actor = conn.assigns.current_user

    with %Accounts.User{} = target <- find_target(raw_id, &Accounts.can_deactivate?(actor, &1)),
         {:ok, user} <- Accounts.deactivate_user_by(actor, target, params["confirmacao"]) do
      UfvisionWeb.Auth.disconnect_live(user)

      conn
      |> put_flash(:info, "A conta de #{user.name} foi desativada.")
      |> redirect(to: ~p"/usuarios")
    else
      {:error, :wrong_name} ->
        render_deactivation(conn, find_target(raw_id), "O nome não confere. A conta não mudou.")

      _ ->
        forbidden(conn)
    end
  end

  def reactivate(conn, %{"id" => raw_id}) do
    with %Accounts.User{} = target <- find_target(raw_id),
         {:ok, user} <- Accounts.reactivate_user_by(conn.assigns.current_user, target) do
      conn
      |> put_flash(
        :info,
        "#{user.name} voltou como #{Accounts.position_label(user)}, com a mesma senha de antes."
      )
      |> redirect(to: ~p"/usuarios")
    else
      _ -> forbidden(conn)
    end
  end

  # ---------------------------------------------------------------- Auxiliares

  defp position_message(user),
    do: "#{user.name} agora é #{Accounts.position_label(user)}."

  # `nil` para id inválido, inexistente ou de quem não pode ter o cargo trocado.
  defp position_target(conn, raw_id),
    do: find_target(raw_id, &Accounts.can_change_position?(conn.assigns.current_user, &1))

  defp find_target(raw_id, allowed? \\ fn _user -> true end) do
    with id when is_integer(id) <- parse_id(raw_id),
         %Accounts.User{} = target <- Accounts.get_user(id),
         true <- allowed?.(target) do
      target
    else
      _ -> nil
    end
  end

  defp render_deactivation(conn, target, error) do
    render(conn, :deactivate, page_title: "Desativar conta", target: target, error: error)
  end

  defp render_position(conn, target, params, changeset) do
    render(conn, :position,
      page_title: "Alterar cargo",
      target: target,
      params: params,
      changeset: changeset,
      sectors: Accounts.list_sectors(),
      captaincies: Accounts.list_captaincies()
    )
  end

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
      sectors: Accounts.list_sectors(),
      captaincies: Accounts.list_captaincies()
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
    |> redirect(to: UfvisionWeb.Auth.home_path(conn.assigns.current_user))
  end
end

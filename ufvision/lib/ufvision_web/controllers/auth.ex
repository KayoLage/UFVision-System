defmodule UfvisionWeb.Auth do
  @moduledoc """
  Autenticação por sessão (cookie assinado).

  Este módulo é usado de três formas (as duas primeiras, como na unidade 4.4):

    * **Module plug** (`init/1` + `call/2`): roda em TODA requisição do pipeline
      `:browser`, lê o `user_id` da sessão e deixa o usuário disponível em
      `conn.assigns.current_user` (`@current_user` nos templates). Vale `nil`
      quando ninguém está logado.

    * **Function plug** (`authenticate_user/2`): usado no router para trancar
      rotas que exigem login.

    * **on_mount** (`on_mount/4`): a mesma tranca para as telas LiveView, que
      continuam por WebSocket, sem passar de novo pelos plugs do router.
  """
  import Plug.Conn
  import Phoenix.Controller
  use UfvisionWeb, :verified_routes

  alias Phoenix.LiveView
  alias Ufvision.Accounts

  def init(opts), do: opts

  def call(conn, _opts) do
    user_id = get_session(conn, :user_id)
    user = user_id && Accounts.get_user(user_id)
    conn |> assign(:current_user, user) |> ensure_live_socket_id(user)
  end

  # Sessões de antes de existir a chave: sem ela, `disconnect_live/1` não as alcança.
  defp ensure_live_socket_id(conn, user) do
    if user && !get_session(conn, :live_socket_id),
      do: put_session(conn, :live_socket_id, live_socket_id(user)),
      else: conn
  end

  @doc "Guarda o usuário na sessão. `renew: true` previne session fixation."
  def login(conn, user) do
    conn
    |> assign(:current_user, user)
    |> put_session(:user_id, user.id)
    |> put_session(:live_socket_id, live_socket_id(user))
    |> configure_session(renew: true)
  end

  @doc "Descarta TODA a sessão e derruba as telas LiveView abertas."
  def logout(conn) do
    if user = conn.assigns[:current_user], do: disconnect_live(user)
    configure_session(conn, drop: true)
  end

  @doc """
  Derruba as conexões LiveView de `user`. Elas tentam reconectar e passam de novo
  por `on_mount/4`, que decide se a pessoa ainda pode ficar.
  """
  def disconnect_live(user) do
    UfvisionWeb.Endpoint.broadcast(live_socket_id(user), "disconnect", %{})
  end

  defp live_socket_id(user), do: "users_sessions:#{user.id}"

  @doc "Exige login e senha definitiva nas telas LiveView da área da equipe."
  def on_mount(:require_team_member, _params, session, socket) do
    user = session["user_id"] && Accounts.get_user(session["user_id"])

    cond do
      is_nil(user) ->
        {:halt, LiveView.redirect(socket, to: ~p"/sessions/new")}

      user.must_change_password ->
        {:halt, LiveView.redirect(socket, to: ~p"/conta/senha")}

      true ->
        # O aviso de uma ação some quando a pessoa faz a próxima.
        socket =
          socket
          |> Phoenix.Component.assign(:current_user, user)
          |> LiveView.attach_hook(:clear_flash, :handle_event, fn _event, _params, socket ->
            {:cont, LiveView.clear_flash(socket)}
          end)

        {:cont, socket}
    end
  end

  @doc """
  Function plug: quem está com senha provisória (conta nova ou redefinida) só
  acessa a tela de troca de senha até definir uma nova.
  """
  def require_password_change(conn, _opts) do
    user = conn.assigns.current_user

    if user && user.must_change_password do
      conn
      |> put_flash(:info, "Defina uma nova senha para continuar.")
      |> redirect(to: ~p"/conta/senha")
      |> halt()
    else
      conn
    end
  end

  @doc "Function plug: barra quem não está logado e manda para o login."
  def authenticate_user(conn, _opts) do
    if conn.assigns.current_user do
      conn
    else
      conn
      |> put_flash(:error, "Faça login para acessar a área da equipe.")
      |> redirect(to: ~p"/sessions/new")
      |> halt()
    end
  end
end

defmodule UfvisionWeb.Auth do
  @moduledoc """
  Autenticação por sessão (cookie assinado).

  Este módulo é usado de três formas (as duas primeiras, como na unidade 4.4):

    * **Module plug** (`init/1` + `call/2`): roda em TODA requisição do pipeline
      `:browser`, confere a sessão e deixa o usuário disponível em
      `conn.assigns.current_user` (`@current_user` nos templates). Vale `nil`
      quando ninguém está logado.

    * **Function plug** (`authenticate_user/2`): usado no router para trancar
      rotas que exigem login.

    * **on_mount** (`on_mount/4`): a mesma tranca para as telas LiveView, que
      continuam por WebSocket, sem passar de novo pelos plugs do router.

  A sessão só vale com a senha que estava em uso no login e por 12 horas. As duas
  coisas são conferidas aqui porque o cookie sozinho não garante nenhuma: ele é uma
  cópia no navegador, e o prazo dele é só um pedido para o navegador apagá-lo.
  """
  import Plug.Conn
  import Phoenix.Controller
  use UfvisionWeb, :verified_routes

  alias Phoenix.LiveView
  alias Ufvision.Accounts
  alias UfvisionWeb.Plugs.SafeParams

  @max_age_s 12 * 60 * 60

  def init(opts), do: opts

  def call(conn, _opts), do: assign(conn, :current_user, conn |> get_session() |> session_user())

  # `nil` se a senha mudou depois do login (ou foi redefinida), se a conta foi desativada
  # ou se já passou do prazo.
  defp session_user(%{"user_id" => id, "password_stamp" => stamp, "logged_in_at" => at}) do
    user = Accounts.get_user(id)

    if user && Accounts.active?(user) && stamp == password_stamp(user) &&
         now_s() - at < @max_age_s,
       do: user
  end

  defp session_user(_session), do: nil

  # Muda junto com a senha e não revela nada dela: o hash já tem um sal aleatório.
  defp password_stamp(user),
    do: :sha256 |> :crypto.hash(user.password_hash) |> Base.url_encode64(padding: false)

  defp now_s, do: System.system_time(:second)

  @doc "Primeira página da área da equipe. O orientador não bate ponto: começa no calendário."
  def home_path(%{role: :advisor}), do: ~p"/calendario"
  def home_path(_user), do: ~p"/ponto"

  @doc "Guarda o usuário na sessão. `renew: true` previne session fixation."
  def login(conn, user) do
    conn
    |> assign(:current_user, user)
    |> put_session(:user_id, user.id)
    |> put_session(:password_stamp, password_stamp(user))
    |> put_session(:logged_in_at, now_s())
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
    user = session_user(session)

    cond do
      is_nil(user) ->
        {:halt, LiveView.redirect(socket, to: ~p"/sessions/new")}

      user.must_change_password ->
        {:halt, LiveView.redirect(socket, to: ~p"/conta/senha")}

      true ->
        # Uma tela aberta não passa de novo por aqui: ela mesma se fecha no fim do prazo.
        if LiveView.connected?(socket) do
          remaining_s = max(session["logged_in_at"] + @max_age_s - now_s(), 0)
          Process.send_after(self(), :session_expired, :timer.seconds(remaining_s))
        end

        # O aviso de uma ação some quando a pessoa faz a próxima.
        socket =
          socket
          |> Phoenix.Component.assign(:current_user, user)
          |> LiveView.attach_hook(:session_expired, :handle_info, fn
            :session_expired, socket ->
              {:halt, LiveView.redirect(socket, to: ~p"/sessions/new")}

            _other, socket ->
              {:cont, socket}
          end)
          |> LiveView.attach_hook(:safe_params, :handle_event, fn _event, params, socket ->
            {if(SafeParams.safe?(params), do: :cont, else: :halt), socket}
          end)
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

  @doc """
  Function plug: barra quem não está logado e manda para o login. O navegador não guarda
  as páginas da equipe: em um computador compartilhado, o botão Voltar as mostraria
  mesmo depois de "Sair".
  """
  def authenticate_user(conn, _opts) do
    if conn.assigns.current_user do
      put_resp_header(conn, "cache-control", "no-store")
    else
      conn
      |> put_flash(:error, "Faça login para acessar a área da equipe.")
      |> redirect(to: ~p"/sessions/new")
      |> halt()
    end
  end
end

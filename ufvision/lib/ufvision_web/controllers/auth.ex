defmodule UfvisionWeb.Auth do
  @moduledoc """
  Autenticação por sessão (cookie assinado).

  Este módulo é usado de duas formas (como na unidade 4.4):

    * **Module plug** (`init/1` + `call/2`): roda em TODA requisição do pipeline
      `:browser`, lê o `user_id` da sessão e deixa o usuário disponível em
      `conn.assigns.current_user` (`@current_user` nos templates). Vale `nil`
      quando ninguém está logado.

    * **Function plug** (`authenticate_user/2`): usado no router para trancar
      rotas que exigem login.
  """
  import Plug.Conn
  import Phoenix.Controller
  use UfvisionWeb, :verified_routes

  alias Ufvision.Accounts

  def init(opts), do: opts

  def call(conn, _opts) do
    user_id = get_session(conn, :user_id)
    user = user_id && Accounts.get_user(user_id)
    assign(conn, :current_user, user)
  end

  @doc "Guarda o usuário na sessão. `renew: true` previne session fixation."
  def login(conn, user) do
    conn
    |> assign(:current_user, user)
    |> put_session(:user_id, user.id)
    |> configure_session(renew: true)
  end

  @doc "Descarta TODA a sessão."
  def logout(conn) do
    configure_session(conn, drop: true)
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

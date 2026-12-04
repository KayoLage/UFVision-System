defmodule UfvisionWeb.SessionController do
  @moduledoc "Login (new/create) e logout (delete)."
  use UfvisionWeb, :controller

  alias Ufvision.Accounts
  alias UfvisionWeb.Auth

  def new(conn, _params) do
    # Quem já está logado não precisa ver o formulário de novo.
    if conn.assigns.current_user do
      redirect(conn, to: ~p"/ponto")
    else
      render_login(conn, "", nil)
    end
  end

  def create(conn, %{"session" => %{"email" => email, "password" => password}})
      when is_binary(email) and is_binary(password) do
    case Accounts.authenticate_by_email_and_pass(email, password) do
      {:ok, user} ->
        conn
        |> Auth.login(user)
        |> redirect(to: ~p"/ponto")

      {:error, _reason} ->
        # Mesma mensagem para "e-mail inexistente" e "senha errada".
        render_login(conn, email, "E-mail ou senha incorretos.")
    end
  end

  # Formulário adulterado / parâmetros faltando.
  def create(conn, _params) do
    render_login(conn, "", "Informe e-mail e senha.")
  end

  def delete(conn, _params) do
    conn
    |> Auth.logout()
    |> redirect(to: ~p"/")
  end

  defp render_login(conn, email, error) do
    render(conn, :new,
      page_title: "Entrar",
      email: email,
      error: error,
      # Só aparece em desenvolvimento (ver config/dev.exs).
      demo_credentials: Application.get_env(:ufvision, :demo_credentials, false)
    )
  end
end

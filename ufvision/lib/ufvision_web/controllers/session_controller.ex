defmodule UfvisionWeb.SessionController do
  @moduledoc "Login (new/create) e logout (delete)."
  use UfvisionWeb, :controller

  alias Ufvision.{Accounts, RateLimiter}
  alias UfvisionWeb.Auth

  # Anti força-bruta: no máximo 5 tentativas por e-mail a cada 10 minutos.
  # A contagem vale para QUALQUER e-mail digitado (existente ou não), então o
  # limite também não revela quais e-mails estão cadastrados.
  # Contrapartida assumida: quem errar 5 vezes o e-mail de outra pessoa a
  # bloqueia por até 10 minutos.
  @login_limit 5
  @login_window :timer.minutes(10)

  def new(conn, _params) do
    # Quem já está logado não precisa ver o formulário de novo.
    if conn.assigns.current_user do
      redirect(conn, to: Auth.home_path(conn.assigns.current_user))
    else
      render_login(conn, "", nil)
    end
  end

  def create(conn, %{"session" => %{"email" => email, "password" => password}})
      when is_binary(email) and is_binary(password) do
    key = {:login, limiter_key(email)}

    case RateLimiter.check(key, @login_limit, @login_window) do
      :ok ->
        authenticate(conn, email, password, key)

      {:error, retry_ms} ->
        conn
        |> put_status(:too_many_requests)
        |> render_login(
          email,
          "Muitas tentativas de login. Tente novamente em #{minutes(retry_ms)} min."
        )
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

  defp authenticate(conn, email, password, key) do
    case Accounts.authenticate_by_email_and_pass(email, password) do
      {:ok, user} ->
        RateLimiter.reset(key)

        conn
        |> Auth.login(user)
        |> redirect(to: Auth.home_path(user))

      {:error, _reason} ->
        # Mesma mensagem para "e-mail inexistente" e "senha errada".
        render_login(conn, email, "E-mail ou senha incorretos.")
    end
  end

  defp limiter_key(email), do: email |> String.trim() |> String.downcase() |> String.slice(0, 160)

  defp minutes(ms), do: max(ceil(ms / 60_000), 1)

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

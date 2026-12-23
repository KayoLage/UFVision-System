defmodule UfvisionWeb.SenhaController do
  @moduledoc """
  "Esqueci a senha": pedir o link por e-mail (new/create) e criar a senha nova por
  ele (edit/update). Páginas públicas, porque quem esqueceu a senha não consegue
  entrar. As regras do link vivem em `Ufvision.Accounts.PasswordReset`.
  """
  use UfvisionWeb, :controller

  alias Ufvision.Accounts.PasswordReset
  alias Ufvision.RateLimiter
  alias UfvisionWeb.{Auth, SessionController}

  # Por e-mail digitado, com conta ou não: evita encher a caixa de alguém e não
  # revela quais e-mails estão cadastrados.
  @limit 3
  @window :timer.minutes(15)

  def new(conn, _params) do
    user = conn.assigns.current_user

    render(conn, :new,
      page_title: "Esqueci a senha",
      available: PasswordReset.available?(),
      email: user && user.email
    )
  end

  def create(conn, %{"senha" => %{"email" => email}}) when is_binary(email) do
    case RateLimiter.check(
           {:password_reset, SessionController.limiter_key(email)},
           @limit,
           @window
         ) do
      :ok ->
        PasswordReset.request(email, &url(~p"/senha/nova/#{&1}"))

        conn
        |> put_flash(
          :info,
          "Se houver uma conta com o e-mail #{String.slice(email, 0, 160)}, o link chega em alguns minutos. " <>
            "Confira também a caixa de spam."
        )
        |> redirect(to: ~p"/senha/esqueci")

      {:error, retry_ms} ->
        conn
        |> put_flash(
          :error,
          "Muitos pedidos para este e-mail. Tente novamente em #{SessionController.minutes(retry_ms)} min."
        )
        |> redirect(to: ~p"/senha/esqueci")
    end
  end

  def create(conn, _params), do: redirect(conn, to: ~p"/senha/esqueci")

  def edit(conn, %{"token" => token}) do
    case PasswordReset.verify(token) do
      {:ok, _user} -> render_form(conn, token, [])
      :error -> expired(conn)
    end
  end

  def update(conn, %{"token" => token} = params) do
    attrs = if is_map(params["conta"]), do: params["conta"], else: %{}

    case PasswordReset.reset(token, attrs) do
      {:ok, user} ->
        # A troca encerra as sessões abertas, e quem errou a senha demais volta a poder entrar.
        Auth.disconnect_live(user)
        SessionController.reset_limit(user.email)

        conn
        |> put_flash(:info, "Senha alterada. Entre com a nova.")
        |> redirect(to: ~p"/sessions/new")

      {:error, changeset} ->
        labels = %{password: "Nova senha", password_confirmation: "Confirmação"}
        render_form(conn, token, UfvisionWeb.FormErrors.messages(changeset, labels))

      :error ->
        expired(conn)
    end
  end

  defp render_form(conn, token, errors),
    do: render(conn, :edit, page_title: "Nova senha", token: token, errors: errors)

  defp expired(conn) do
    conn
    |> put_flash(:error, "Este link não vale mais. Peça um novo.")
    |> redirect(to: ~p"/senha/esqueci")
  end
end

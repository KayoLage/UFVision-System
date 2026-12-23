defmodule Ufvision.Accounts.PasswordReset do
  @moduledoc """
  "Esqueci a senha": manda por e-mail um link para criar uma nova.

  O código do link é assinado pelo servidor e vale por 1 hora. Ele leva a marca da
  senha atual, então deixa de valer assim que a senha muda, e por isso só funciona
  uma vez, sem precisar ser guardado no banco.
  """
  import Swoosh.Email

  require Logger

  alias Ufvision.{Accounts, Mailer, Repo}
  alias Ufvision.Accounts.User

  @salt "password reset"
  @max_age_s 60 * 60

  @doc "Falso quando o servidor não tem como enviar e-mail (ver `config/runtime.exs`)."
  def available?, do: Application.fetch_env!(:ufvision, :mail_from) != nil

  @doc """
  Envia o link, se houver uma conta com esse e-mail. Responde sempre `:ok`, e sem
  esperar o envio: nem a resposta nem a demora dela revelam quem tem conta.

  `url_fun` recebe o código e devolve o endereço da página.
  """
  def request(email, url_fun) when is_binary(email) do
    user = Accounts.get_user_by_email(email)

    if user && available?() do
      message = message(user, url_fun.(sign(user)))
      {:ok, _pid} = Task.Supervisor.start_child(Ufvision.TaskSupervisor, fn -> send(message) end)
    end

    :ok
  end

  @doc "`{:ok, user}` se o código ainda vale; senão, `:error`."
  def verify(token) when is_binary(token) do
    with {:ok, {id, stamp}} <-
           Phoenix.Token.verify(UfvisionWeb.Endpoint, @salt, token, max_age: @max_age_s),
         %User{} = user <- Accounts.get_user(id),
         true <- stamp == Accounts.password_stamp(user) do
      {:ok, user}
    else
      _ -> :error
    end
  end

  @doc """
  Grava a senha nova. Quem abre o link prova que o e-mail é seu, e por isso a senha
  atual não é pedida. `:error` se o código não vale mais.
  """
  def reset(token, attrs) do
    with {:ok, user} <- verify(token) do
      user
      |> User.password_changeset(attrs, confirmation: true)
      |> Ecto.Changeset.put_change(:must_change_password, false)
      |> Repo.update()
    end
  end

  defp sign(user) do
    Phoenix.Token.sign(UfvisionWeb.Endpoint, @salt, {user.id, Accounts.password_stamp(user)})
  end

  defp send(message) do
    with {:error, reason} <- Mailer.deliver(message) do
      Logger.error("O e-mail de nova senha não foi enviado: #{inspect(reason)}")
    end
  end

  defp message(user, url) do
    name = Accounts.display_name(user)

    new()
    |> from({"UFVision", Application.fetch_env!(:ufvision, :mail_from)})
    |> to({user.name, user.email})
    |> subject("Crie uma nova senha na UFVision")
    |> text_body("""
    Olá, #{name}!

    Recebemos um pedido para criar uma nova senha na área da equipe da UFVision.
    Para continuar, abra este endereço:

    #{url}

    O link vale por 1 hora e funciona uma vez só. Se não foi você que pediu, ignore
    este e-mail: a sua senha continua a mesma.
    """)
    |> html_body("""
    <div style="max-width: 480px; margin: 0 auto; font: 16px/1.5 Arial, sans-serif; color: #181d16;">
      <h1 style="font-size: 22px; color: #19410b;">Crie uma nova senha</h1>
      <p>Olá, #{Plug.HTML.html_escape(name)}!</p>
      <p>Recebemos um pedido para criar uma nova senha na área da equipe da UFVision.</p>
      <p style="margin: 28px 0;">
        <a href="#{url}" style="padding: 14px 24px; border-radius: 8px; background: #19410b; color: #ffffff; font-weight: bold; text-decoration: none;">Criar nova senha</a>
      </p>
      <p style="color: #5c6656; font-size: 14px;">O link vale por 1 hora e funciona uma vez só. Se não foi você que pediu, ignore este e-mail: a sua senha continua a mesma.</p>
    </div>
    """)
  end
end

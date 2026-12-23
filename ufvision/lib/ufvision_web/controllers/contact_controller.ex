defmodule UfvisionWeb.ContactController do
  @moduledoc """
  Recebe o formulário de contato da página inicial (rota pública).
  """
  use UfvisionWeb, :controller

  alias Ufvision.{Contact, RateLimiter, Recruitment}

  # Anti-spam: no máximo 5 envios por IP a cada 10 minutos (contando também os
  # inválidos). ATENÇÃO: atrás de um proxy (ex.: Render) todos os acessos podem
  # chegar com o IP do proxy e dividir a mesma cota. Para este formulário
  # pequeno isso vira um teto global de envios, o que é aceitável.
  @limit 5
  @window :timer.minutes(10)

  def create(conn, params) do
    case RateLimiter.check({:contact, client_ip(conn)}, @limit, @window) do
      :ok ->
        handle(conn, params)

      {:error, _retry_ms} ->
        conn
        |> put_flash(:error, "Muitos envios em sequência. Tente novamente em alguns minutos.")
        |> redirect(to: ~p"/")
    end
  end

  # HONEYPOT: o campo "website" fica escondido para humanos. Robôs costumam
  # preencher tudo; se veio preenchido, fingimos sucesso e NÃO gravamos.
  defp handle(conn, %{"contact" => %{"website" => website}})
       when is_binary(website) and website != "" do
    success(conn)
  end

  defp handle(conn, %{"contact" => params}) when is_map(params) do
    case Contact.create_message(params) do
      {:ok, _message} ->
        success(conn)

      {:error, %Ecto.Changeset{} = changeset} ->
        # Reexibe a página inicial com o que foi digitado e os erros no cartão.
        conn
        |> put_view(html: UfvisionWeb.PageHTML)
        |> render(:home,
          page_title: "Início",
          changeset: changeset,
          open_notice: Recruitment.open_notice()
        )
    end
  end

  # Formulário adulterado / sem parâmetros.
  defp handle(conn, _params) do
    conn
    |> put_flash(:error, "Preencha o formulário de contato.")
    |> redirect(to: ~p"/")
  end

  # Flash com chave própria (:contact): aparece DENTRO do cartão do formulário.
  defp success(conn) do
    conn
    |> put_flash(:contact, "Mensagem recebida! Em breve entraremos em contato.")
    |> redirect(to: ~p"/" <> "#contato")
  end

  defp client_ip(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()
end

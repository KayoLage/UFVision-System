defmodule UfvisionWeb.ContactController do
  @moduledoc """
  Recebe o formulário de contato da página inicial (rota pública).
  """
  use UfvisionWeb, :controller

  alias Ufvision.Contact

  # HONEYPOT: o campo "website" fica escondido para humanos. Robôs costumam
  # preencher tudo; se veio preenchido, fingimos sucesso e NÃO gravamos.
  def create(conn, %{"contact" => %{"website" => website}})
      when is_binary(website) and website != "" do
    success(conn)
  end

  def create(conn, %{"contact" => params}) when is_map(params) do
    case Contact.create_message(params) do
      {:ok, _message} ->
        success(conn)

      {:error, %Ecto.Changeset{} = changeset} ->
        # Reexibe a página inicial com o que foi digitado e os erros no cartão.
        conn
        |> put_view(html: UfvisionWeb.PageHTML)
        |> render(:home, changeset: changeset)
    end
  end

  # Formulário adulterado / sem parâmetros.
  def create(conn, _params) do
    conn
    |> put_flash(:error, "Preencha o formulário de contato.")
    |> redirect(to: ~p"/")
  end

  # Flash com chave própria (:contact): aparece DENTRO do cartão do formulário,
  # e não no topo da página (onde ficaria fora da tela, já que voltamos ao #contato).
  defp success(conn) do
    conn
    |> put_flash(:contact, "Mensagem recebida! Em breve entraremos em contato.")
    |> redirect(to: ~p"/" <> "#contato")
  end
end

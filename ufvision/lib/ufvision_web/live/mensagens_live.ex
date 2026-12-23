defmodule UfvisionWeb.MensagensLive do
  @moduledoc "Mensagens do formulário de contato, para o capitão ler, responder e apagar."
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters, only: [format_datetime: 1]
  import UfvisionWeb.TeamComponents, only: [parse_id: 1]

  alias Ufvision.Contact

  @impl true
  def mount(_params, _session, socket) do
    if Contact.can_read?(socket.assigns.current_user) do
      {:ok, socket |> assign(page_title: "Mensagens") |> load()}
    else
      {:ok,
       socket
       |> put_flash(:error, "Só o capitão pode ler as mensagens.")
       |> redirect(to: UfvisionWeb.Auth.home_path(socket.assigns.current_user))}
    end
  end

  @impl true
  def handle_event("delete", %{"id" => raw_id}, socket) do
    with id when is_integer(id) <- parse_id(raw_id),
         :ok <- Contact.delete_message(socket.assigns.current_user, id) do
      {:noreply, socket |> put_flash(:info, "Mensagem apagada.") |> load()}
    else
      _ -> {:noreply, put_flash(socket, :error, "Não foi possível apagar a mensagem.")}
    end
  end

  # Evento forjado: não há o que fazer.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp load(socket),
    do: assign(socket, :messages, Contact.list_messages(socket.assigns.current_user))

  # O endereço veio de um visitante: escapado para não injetar outros campos no link.
  defp reply_link(message) do
    address = URI.encode(message.email, &(URI.char_unreserved?(&1) or &1 in ~c"@+"))
    "mailto:#{address}?subject=#{URI.encode("Contato com a UFVision", &URI.char_unreserved?/1)}"
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} active={:mensagens}>
      <section class="secao">
        <div class="container">
          <h1>Mensagens</h1>
          <p class="texto-secundario">Enviadas pelo formulário de contato da página inicial.</p>

          <p :if={@messages == []} class="card vazio">Nenhuma mensagem ainda.</p>
          <article :for={message <- @messages} id={"mensagem-#{message.id}"} class="card mensagem">
            <h2 class="mensagem__nome">{message.name}</h2>
            <p class="texto-secundario">{message.email} · {format_datetime(message.inserted_at)}</p>
            <p class="mensagem__texto" phx-no-format>{message.message}</p>
            <a href={reply_link(message)} class="btn btn--pequeno">Responder por e-mail</a>
            <button
              type="button"
              class="btn btn--contorno btn--pequeno"
              phx-click="delete"
              phx-value-id={message.id}
              data-confirm={"Apagar a mensagem de #{message.name}? Não dá para desfazer."}
            >
              Apagar
            </button>
          </article>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

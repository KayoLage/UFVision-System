defmodule UfvisionWeb.EditaisLive do
  @moduledoc """
  Editais do processo seletivo na área da equipe: todos acompanham, e o capitão geral
  publica, edita e exclui. Quem não faz parte da equipe vê a página pública.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.DateTimeField, only: [data: 1, parse_dates: 2]
  import UfvisionWeb.PageHTML, only: [situacao: 1, periodo: 1]
  import UfvisionWeb.TeamComponents, only: [janela: 1, parse_id: 1]

  alias Ufvision.Recruitment
  alias Ufvision.Recruitment.Notice

  @labels %{
    title: "Título",
    description: "Descrição",
    opens_on: "Abertura",
    closes_on: "Encerramento",
    notice_url: "Link do edital",
    apply_url: "Link de inscrição"
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, can_manage: Recruitment.can_manage?(socket.assigns.current_user))}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    socket = assign(socket, notices: Recruitment.list_notices())
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :index, _params),
    do: assign(socket, page_title: "Editais", notice: nil, form: nil)

  defp apply_action(%{assigns: %{can_manage: false}} = socket, _new_or_edit, _params),
    do: denied(socket)

  defp apply_action(socket, :new, _params), do: open_form(socket, "Novo edital", %Notice{})

  defp apply_action(socket, :edit, %{"id" => raw_id}) do
    with id when is_integer(id) <- parse_id(raw_id),
         %Notice{} = notice <- Recruitment.get_notice(id) do
      open_form(socket, "Editar edital", notice)
    else
      _ -> close(socket, :error, "Edital não encontrado.")
    end
  end

  @impl true
  def handle_event(_forged, _params, %{assigns: %{can_manage: false}} = socket),
    do: {:noreply, denied(socket)}

  def handle_event(event, _params, %{assigns: %{form: nil}} = socket)
      when event in ~w(validate save delete),
      do: {:noreply, socket}

  def handle_event("validate", %{"edital" => params}, socket) when is_map(params) do
    params = parse_dates(params, ["opens_on", "closes_on"])
    {:noreply, assign_form(socket, Recruitment.change_notice(socket.assigns.notice, params))}
  end

  def handle_event("save", %{"edital" => params}, socket) when is_map(params) do
    params = parse_dates(params, ["opens_on", "closes_on"])
    %{current_user: user, notice: notice} = socket.assigns

    case Recruitment.save_notice(user, notice, params) do
      {:ok, _notice} -> {:noreply, close(socket, :info, "Edital publicado no site.")}
      {:error, %Ecto.Changeset{} = changeset} -> {:noreply, assign_form(socket, changeset)}
      {:error, :forbidden} -> {:noreply, close(socket, :error, "Sem permissão.")}
    end
  end

  def handle_event("delete", _params, %{assigns: %{notice: %{id: id}}} = socket)
      when is_integer(id) do
    case Recruitment.delete_notice(socket.assigns.current_user, socket.assigns.notice) do
      {:ok, _notice} -> {:noreply, close(socket, :info, "Edital excluído.")}
      {:error, _reason} -> {:noreply, close(socket, :error, "Não foi possível excluir.")}
    end
  end

  # Evento forjado, ou de um formulário que já fechou: não há o que fazer.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp open_form(socket, title, notice) do
    socket
    |> assign(page_title: title, notice: notice)
    |> assign_form(Recruitment.change_notice(notice))
  end

  defp assign_form(socket, changeset) do
    errors =
      if changeset.action, do: UfvisionWeb.FormErrors.messages(changeset, @labels), else: []

    assign(socket, form: to_form(changeset, as: :edital), errors: errors)
  end

  defp denied(socket), do: close(socket, :error, "Só o Capitão Geral publica editais.")

  defp close(socket, kind, message),
    do: socket |> put_flash(kind, message) |> push_patch(to: ~p"/processo-seletivo/editais")

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :rest, :global, include: ~w(required maxlength placeholder)

  defp campo(assigns) do
    ~H"""
    <div class="campo">
      <label for={@field.id}>{@label}</label>
      <input
        type="text"
        id={@field.id}
        name={@field.name}
        value={Phoenix.HTML.Form.normalize_value("text", @field.value)}
        {@rest}
      />
    </div>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} active={:selecao}>
      <section class="secao">
        <div class="container">
          <div class="area-topo">
            <div>
              <h1>Editais</h1>
              <p class="texto-secundario" style="margin: 0;">
                O que está aqui aparece para todos na <.link href={~p"/processo-seletivo"}>página do Processo Seletivo</.link>.
              </p>
            </div>
            <.link :if={@can_manage} patch={~p"/processo-seletivo/editais/novo"} class="btn">
              Novo edital
            </.link>
          </div>

          <p :if={@notices == []} class="card vazio">Nenhum edital publicado ainda.</p>
          <article :for={notice <- @notices} id={"edital-#{notice.id}"} class="card edital">
            <.situacao notice={notice} />
            <h2 class="edital__titulo">{notice.title}</h2>
            <p class="texto-secundario">{periodo(notice)}</p>
            <p :if={!@can_manage && notice.description} class="edital__texto" phx-no-format>{notice.description}</p>
            <a
              :if={!@can_manage}
              href={notice.notice_url}
              class="btn btn--contorno btn--pequeno"
              target="_blank"
              rel="noopener noreferrer"
            >
              Ler o edital
            </a>
            <.link
              :if={@can_manage}
              patch={~p"/processo-seletivo/editais/#{notice.id}"}
              class="btn btn--contorno btn--pequeno"
            >
              Editar
            </.link>
          </article>
        </div>
      </section>

      <.janela
        :if={@form}
        id="modal-edital"
        title={@page_title}
        close={~p"/processo-seletivo/editais"}
      >
        <.form for={@form} id="form-edital" phx-change="validate" phx-submit="save">
          <.campo
            field={@form[:title]}
            label="Título"
            placeholder="Processo Seletivo 2027"
            maxlength="120"
            required
          />
          <div class="modal__dupla">
            <div
              :for={
                {field, label} <- [
                  {@form[:opens_on], "Abertura das inscrições"},
                  {@form[:closes_on], "Último dia de inscrição"}
                ]
              }
              class="campo"
            >
              <label for={field.id}>{label}</label>
              <.data
                id={field.id}
                name={field.name}
                value={field.value}
                min={Date.to_iso8601(Ufvision.Clock.today())}
                required
              />
            </div>
          </div>
          <.campo
            field={@form[:notice_url]}
            label="Link do edital"
            maxlength="500"
            required
          />
          <.campo
            field={@form[:apply_url]}
            label="Link do formulário de inscrição"
            maxlength="500"
          />
          <div class="campo">
            <label for={@form[:description].id}>Descrição</label>
            <textarea
              id={@form[:description].id}
              name={@form[:description].name}
              maxlength="2000"
              placeholder="Vagas, setores, etapas..."
            >{Phoenix.HTML.Form.normalize_value("textarea", @form[:description].value)}</textarea>
          </div>

          <div :if={@errors != []} class="aviso aviso--erro" role="alert">
            <p :for={message <- @errors} style="margin: 0;">{message}</p>
          </div>

          <div class="modal__acoes">
            <button type="submit" class="btn" phx-disable-with="Salvando...">
              {if @notice.id, do: "Salvar", else: "Publicar"}
            </button>
            <button
              :if={@notice.id}
              type="button"
              class="btn btn--contorno btn--excluir"
              phx-click="delete"
              data-confirm="Excluir este edital? Ele some do site e não dá para desfazer."
            >
              Excluir
            </button>
          </div>
        </.form>
      </.janela>
    </Layouts.app>
    """
  end
end

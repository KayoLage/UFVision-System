defmodule UfvisionWeb.ReunioesLive do
  @moduledoc """
  Reuniões da equipe: próximas, anteriores e a janela para marcar, ver e editar.
  As regras de quem pode o quê vivem em `Ufvision.Meetings`.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.DateTimeField, only: [data_hora: 1]
  import UfvisionWeb.Formatters, only: [format_hours: 1, format_period: 2]
  import UfvisionWeb.TeamComponents

  alias Ufvision.{Accounts, Clock, Meetings}
  alias Ufvision.Meetings.Meeting
  alias UfvisionWeb.DateTimeField

  @durations [30, 60, 90, 120, 180, 240]
  @labels %{
    title: "Título",
    starts_at_local: "Início",
    duration_minutes: "Duração",
    in_person: "Formato",
    location: "Local",
    link: "Link",
    agenda: "Pauta",
    notes: "Observações",
    sector_names: "Setores"
  }

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Meetings.subscribe()

    {:ok,
     assign(socket,
       sectors: Map.new(Accounts.list_sectors(), &{&1.name, &1}),
       can_schedule: Meetings.can_schedule?(socket.assigns.current_user)
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    %{sectors: sectors, current_user: user, live_action: action} = socket.assigns

    socket =
      socket
      |> assign(filter: parse_filter(params["setor"], sectors, user))
      |> load_meetings()

    {:noreply, apply_action(socket, action, params)}
  end

  defp apply_action(socket, :index, _params),
    do: assign(socket, page_title: "Reuniões", meeting: nil, form: nil)

  defp apply_action(%{assigns: %{can_schedule: false}} = socket, :new, _params),
    do: denied(socket)

  defp apply_action(socket, :new, _params) do
    # Já vem com o setor filtrado marcado (ou o de quem está marcando).
    sector = socket.assigns.filter || socket.assigns.current_user.sector
    meeting = %Meeting{sector_names: [sector]}

    socket
    |> assign(page_title: "Nova reunião", meeting: meeting)
    |> assign_form(Meetings.change_meeting(meeting))
  end

  defp apply_action(socket, :show, %{"id" => raw_id}) do
    with id when is_integer(id) <- parse_id(raw_id),
         %Meeting{} = meeting <- Meetings.get_meeting(id) do
      socket
      |> assign(page_title: meeting.title, meeting: meeting)
      |> assign_form(Meetings.change_meeting(meeting))
    else
      _ -> close(socket, :error, "Reunião não encontrada.")
    end
  end

  # ------------------------------------------------------------------- Eventos

  @impl true
  def handle_event("validate", %{"reuniao" => params}, socket) do
    params = DateTimeField.join(params, ["starts_at_local"])
    {:noreply, assign_form(socket, Meetings.change_meeting(socket.assigns.meeting, params))}
  end

  def handle_event("save", %{"reuniao" => params}, socket) do
    params = DateTimeField.join(params, ["starts_at_local"])
    %{current_user: user, meeting: meeting} = socket.assigns

    {result, message} =
      if meeting.id,
        do: {save_changes(user, meeting.id, params), "Reunião atualizada."},
        else: {Meetings.create_meeting(user, params), "Reunião marcada."}

    case result do
      {:ok, _meeting} -> {:noreply, close(socket, :info, message)}
      {:error, %Ecto.Changeset{} = changeset} -> {:noreply, assign_form(socket, changeset)}
      {:error, _reason} -> {:noreply, denied(socket)}
    end
  end

  def handle_event("invite_all", _params, socket) do
    params = Map.put(socket.assigns.form.params, "sector_names", Map.keys(socket.assigns.sectors))
    {:noreply, assign_form(socket, Meetings.change_meeting(socket.assigns.meeting, params))}
  end

  def handle_event("delete", _params, socket) do
    case Meetings.delete_meeting(socket.assigns.current_user, socket.assigns.meeting) do
      {:ok, _meeting} -> {:noreply, close(socket, :info, "Reunião cancelada.")}
      {:error, _reason} -> {:noreply, denied(socket)}
    end
  end

  @impl true
  def handle_info(:meetings_changed, socket), do: {:noreply, load_meetings(socket)}

  # ---------------------------------------------------------------- Auxiliares

  # Busca de novo: a reunião pode ter mudado ou sumido com o formulário aberto.
  defp save_changes(user, id, params) do
    case Meetings.get_meeting(id) do
      nil -> {:error, :not_found}
      meeting -> Meetings.update_meeting(user, meeting, params)
    end
  end

  defp load_meetings(socket) do
    filter = socket.assigns.filter
    assign(socket, upcoming: Meetings.list_upcoming(filter), past: Meetings.list_past(filter))
  end

  defp assign_form(socket, changeset) do
    errors =
      if changeset.action, do: UfvisionWeb.FormErrors.messages(changeset, @labels), else: []

    assign(socket,
      form: to_form(changeset, as: :reuniao),
      errors: errors,
      period: period(changeset),
      chosen: Ecto.Changeset.get_field(changeset, :sector_names)
    )
  end

  # Confirma por extenso o que foi escolhido, no formato brasileiro.
  defp period(changeset) do
    with %NaiveDateTime{} = local <- Ecto.Changeset.get_field(changeset, :starts_at_local),
         minutes when is_integer(minutes) <-
           Ecto.Changeset.get_field(changeset, :duration_minutes) do
      local |> Clock.local_to_utc() |> format_period(minutes)
    else
      _ -> nil
    end
  end

  defp close(socket, kind, message) do
    socket |> put_flash(kind, message) |> push_patch(to: list_path(socket.assigns.filter))
  end

  defp denied(socket),
    do: close(socket, :error, "Reunião não encontrada ou sem permissão para alterá-la.")

  # ------------------------------------------------------------- Para o template

  defp list_path(filter), do: ~p"/reunioes?#{[setor: filter_param(filter)]}"
  defp new_path(filter), do: ~p"/reunioes/nova?#{[setor: filter_param(filter)]}"

  defp meeting_path(meeting, filter),
    do: ~p"/reunioes/#{meeting}?#{[setor: filter_param(filter)]}"

  defp duration_options(current) do
    [current | @durations]
    |> Enum.filter(&is_integer/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(&{format_hours(&1 / 60), &1})
  end

  defp checked?(field), do: Phoenix.HTML.Form.normalize_value("checkbox", field.value)

  # "Sala 3 · Online"
  defp place(meeting) do
    [meeting.in_person && (meeting.location || "Presencial"), meeting.online && "Online"]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  attr :id, :string, required: true
  attr :meetings, :list, required: true
  attr :sectors, :map, required: true
  attr :filter, :string, required: true
  attr :empty, :string, required: true

  defp lista(assigns) do
    ~H"""
    <p :if={@meetings == []} class="texto-secundario">{@empty}</p>
    <ul :if={@meetings != []} class="reunioes" id={@id}>
      <li :for={meeting <- @meetings} :key={meeting.id} id={"reuniao-#{meeting.id}"} class="reuniao">
        <.data_reuniao date={Clock.today(meeting.starts_at)} />
        <div class="reuniao__corpo">
          <.link patch={meeting_path(meeting, @filter)} class="reuniao__titulo">
            {meeting.title}
          </.link>
          <p class="texto-secundario" style="margin: 0;">
            {format_period(meeting.starts_at, meeting.duration_minutes)} · {place(meeting)}
          </p>
          <div class="reuniao__setores"><.convidados meeting={meeting} sectors={@sectors} /></div>
        </div>
      </li>
    </ul>
    """
  end
end

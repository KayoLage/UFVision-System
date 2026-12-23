defmodule UfvisionWeb.TarefasLive do
  @moduledoc """
  Quadro de tarefas (Kanban). As regras de quem pode o quê vivem em
  `Ufvision.Tasks`; aqui elas só decidem o que mostrar.

  O filtro (`?setor=`) e a tarefa aberta ficam na URL, então dá para recarregar a
  página ou compartilhar o link.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters, only: [format_date: 1, format_period: 2]
  import UfvisionWeb.TeamComponents

  alias Ufvision.{Accounts, Clock, Meetings, Tasks}
  alias Ufvision.Tasks.Task

  @columns [todo: "A fazer", doing: "Em andamento", done: "Concluído"]
  @meetings_shown 3
  @labels %{
    title: "Título",
    description: "Descrição",
    due_on: "Prazo",
    sector: "Setor",
    assignee_id: "Responsável"
  }

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Tasks.subscribe()
      Meetings.subscribe()
    end

    {:ok,
     assign(socket,
       columns: @columns,
       sectors: Map.new(Accounts.list_sectors(), &{&1.name, &1}),
       announcement: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    %{sectors: sectors, current_user: user, live_action: action} = socket.assigns

    socket =
      socket
      |> assign(filter: parse_filter(params["setor"], sectors, user))
      |> load_board()
      |> load_meetings()

    {:noreply, apply_action(socket, action, params)}
  end

  defp apply_action(socket, :index, _params),
    do: assign(socket, page_title: "Tarefas", task: nil, form: nil)

  defp apply_action(socket, :new, _params) do
    %{current_user: user, filter: filter} = socket.assigns
    sector = if user.role == :captain && filter, do: filter, else: user.sector

    socket
    |> assign(page_title: "Nova tarefa", task: %Task{sector: sector})
    |> assign_form(Tasks.change_task(%Task{sector: sector}))
  end

  defp apply_action(socket, :show, %{"id" => raw_id}) do
    with id when is_integer(id) <- parse_id(raw_id),
         %Task{} = task <- Tasks.get_task(id) do
      socket
      |> assign(page_title: task.title, task: task)
      |> assign_form(Tasks.change_task(task))
    else
      _ -> close(socket, :error, "Tarefa não encontrada.")
    end
  end

  # ------------------------------------------------------------------- Eventos

  @impl true
  def handle_event("validate", %{"tarefa" => params}, socket) do
    {:noreply, assign_form(socket, Tasks.change_task(socket.assigns.task, params))}
  end

  def handle_event("save", %{"tarefa" => params}, socket) do
    %{current_user: user, task: task} = socket.assigns

    {result, message} =
      if task.id,
        do: {save_changes(user, task.id, params), "Tarefa atualizada."},
        else: {Tasks.create_task(user, params), "Tarefa criada."}

    case result do
      {:ok, _task} -> {:noreply, close(socket, :info, message)}
      {:error, %Ecto.Changeset{} = changeset} -> {:noreply, assign_form(socket, changeset)}
      {:error, _reason} -> {:noreply, denied(socket)}
    end
  end

  def handle_event("delete", _params, socket) do
    case Tasks.delete_task(socket.assigns.current_user, socket.assigns.task) do
      {:ok, _task} -> {:noreply, close(socket, :info, "Tarefa excluída.")}
      {:error, _reason} -> {:noreply, denied(socket)}
    end
  end

  # Vem do arrastar (hook Quadro) e dos botões do cartão. O hook usa a resposta
  # para devolver o cartão ao lugar quando o servidor recusa.
  def handle_event("move", %{"id" => id, "status" => status} = params, socket) do
    status = Enum.find(Task.statuses(), &(to_string(&1) == status))
    before_id = parse_id(params["before_id"])

    case Tasks.move_task(socket.assigns.current_user, parse_id(id) || 0, status, before_id) do
      {:ok, task} ->
        message = "“#{task.title}” movida para #{@columns[status]}."
        {:reply, %{ok: true}, assign(socket, :announcement, message)}

      {:error, _reason} ->
        {:reply, %{ok: false}, put_flash(socket, :error, "Não foi possível mover a tarefa.")}
    end
  end

  @impl true
  def handle_info(:tasks_changed, socket), do: {:noreply, load_board(socket)}
  def handle_info(:meetings_changed, socket), do: {:noreply, load_meetings(socket)}

  # ---------------------------------------------------------------- Auxiliares

  # Busca de novo: a tarefa pode ter mudado de setor ou sumido com o formulário aberto.
  defp save_changes(user, id, params) do
    case Tasks.get_task(id) do
      nil -> {:error, :not_found}
      task -> Tasks.update_task(user, task, params)
    end
  end

  defp load_board(socket) do
    tasks = Enum.group_by(Tasks.list_tasks(socket.assigns.filter), & &1.status)
    assign(socket, tasks: tasks, today: Clock.today())
  end

  # As próximas reuniões aparecem junto das tarefas do setor.
  defp load_meetings(socket) do
    upcoming = Meetings.list_upcoming(socket.assigns.filter)
    assign(socket, meetings: Enum.take(upcoming, @meetings_shown))
  end

  defp assign_form(socket, changeset) do
    sector = Ecto.Changeset.get_field(changeset, :sector)

    assign(socket,
      form: to_form(changeset, as: :tarefa),
      errors:
        if(changeset.action, do: UfvisionWeb.FormErrors.messages(changeset, @labels), else: []),
      people: if(sector, do: Accounts.list_users_in(sector), else: [])
    )
  end

  defp close(socket, kind, message) do
    socket |> put_flash(kind, message) |> push_patch(to: board_path(socket.assigns.filter))
  end

  defp denied(socket),
    do: close(socket, :error, "Tarefa não encontrada ou sem permissão para alterá-la.")

  # ------------------------------------------------------------- Para o template

  defp board_path(filter), do: ~p"/tarefas?#{[setor: filter_param(filter)]}"
  defp new_path(filter), do: ~p"/tarefas/nova?#{[setor: filter_param(filter)]}"
  defp task_path(task, filter), do: ~p"/tarefas/#{task.id}?#{[setor: filter_param(filter)]}"

  # Colunas vizinhas de `status`, para os botões de mover: {anterior, próxima}.
  defp neighbors(:todo), do: {nil, :doing}
  defp neighbors(:doing), do: {:todo, :done}
  defp neighbors(:done), do: {:doing, nil}

  # Prazo em destaque só enquanto a tarefa não foi concluída.
  defp due_label(%Task{status: :done, due_on: due_on}, _today), do: {format_date(due_on), nil}

  defp due_label(%Task{due_on: due_on}, today) do
    case Date.diff(due_on, today) do
      days when days < 0 -> {"Atrasada · #{format_date(due_on)}", "prazo--atrasado"}
      0 -> {"Vence hoje", "prazo--proximo"}
      1 -> {"Vence amanhã", "prazo--proximo"}
      _ -> {format_date(due_on), nil}
    end
  end

  attr :task, Task, required: true
  attr :today, Date, required: true

  defp prazo(assigns) do
    {label, class} = due_label(assigns.task, assigns.today)
    assigns = assign(assigns, label: label, class: class)

    ~H"""
    <span class={["prazo", @class]}><span class="sr-only">Prazo: </span>{@label}</span>
    """
  end

  attr :task, Task, required: true
  attr :status, :atom, required: true
  attr :label, :string, required: true
  attr :arrow, :string, required: true

  defp botao_mover(assigns) do
    ~H"""
    <button
      type="button"
      class="tarefa__mover"
      phx-click="move"
      phx-value-id={@task.id}
      phx-value-status={@status}
      aria-label={"Mover “#{@task.title}” para #{@label}"}
      title={"Mover para #{@label}"}
    >{@arrow}</button>
    """
  end
end

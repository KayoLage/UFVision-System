defmodule UfvisionWeb.TarefasLive do
  @moduledoc """
  Tarefas em um card por setor, que abre e mostra o quadro (Kanban) dele; o
  filtro mostra um setor só. As regras de quem pode o quê vivem em
  `Ufvision.Tasks`; aqui elas só decidem o que mostrar.

  O filtro (`?setor=`) e a tarefa aberta ficam na URL, então dá para recarregar a
  página ou compartilhar o link.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.DateTimeField, only: [data: 1, parse_dates: 2]
  import UfvisionWeb.Formatters, only: [format_date: 1]
  import UfvisionWeb.TeamComponents

  alias Ufvision.{Accounts, Clock, Tasks}
  alias Ufvision.Accounts.Sector
  alias Ufvision.Tasks.Task

  @columns [todo: "A fazer", doing: "Em andamento", done: "Concluído"]
  @labels %{
    title: "Título",
    description: "Descrição",
    due_on: "Prazo",
    sector: "Setor",
    assignee_id: "Responsável"
  }

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Tasks.subscribe()

    {:ok,
     assign(socket,
       columns: @columns,
       can_create: Tasks.can_create?(socket.assigns.current_user),
       sectors: Accounts.sectors_by_name(),
       # setores com o card aberto; cada um começa vendo o seu
       open: MapSet.new([socket.assigns.current_user.sector]),
       announcement: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    %{sectors: sectors, live_action: action} = socket.assigns

    socket =
      socket
      |> assign(filter: if(is_map_key(sectors, params["setor"]), do: params["setor"]))
      |> load_board()

    {:noreply, apply_action(socket, action, params)}
  end

  defp apply_action(socket, :index, _params),
    do: assign(socket, page_title: "Tarefas", task: nil, form: nil)

  defp apply_action(%{assigns: %{can_create: false}} = socket, :new, _params),
    do: denied(socket)

  # `?para=` é o setor do card onde clicaram em "Nova tarefa".
  defp apply_action(socket, :new, params) do
    %{current_user: user, filter: filter, sectors: sectors} = socket.assigns
    chosen = if is_map_key(sectors, params["para"]), do: params["para"], else: filter
    sector = if chosen && Tasks.can_contribute?(user, chosen), do: chosen, else: user.sector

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
  def handle_event(event, _params, %{assigns: %{form: nil}} = socket)
      when event in ~w(validate save delete),
      do: {:noreply, socket}

  def handle_event("validate", %{"tarefa" => params}, socket) when is_map(params) do
    params = parse_dates(params, ["due_on"])
    {:noreply, assign_form(socket, Tasks.change_task(socket.assigns.task, params))}
  end

  def handle_event("save", %{"tarefa" => params}, socket) when is_map(params) do
    params = parse_dates(params, ["due_on"])
    %{current_user: user, task: task} = socket.assigns

    {result, message} =
      if task.id,
        do: {save_changes(user, task.id, params), "Tarefa atualizada."},
        else: {Tasks.create_task(user, params), "Tarefa criada."}

    case result do
      {:ok, task} -> {:noreply, socket |> open_sector(task.sector) |> close(:info, message)}
      {:error, %Ecto.Changeset{} = changeset} -> {:noreply, assign_form(socket, changeset)}
      {:error, _reason} -> {:noreply, denied(socket)}
    end
  end

  def handle_event("delete", _params, %{assigns: %{task: %{id: id}}} = socket)
      when is_integer(id) do
    case Tasks.delete_task(socket.assigns.current_user, socket.assigns.task) do
      {:ok, _task} -> {:noreply, close(socket, :info, "Tarefa excluída.")}
      {:error, _reason} -> {:noreply, denied(socket)}
    end
  end

  def handle_event("toggle", %{"sector" => sector}, socket) do
    if sector in socket.assigns.open,
      do: {:noreply, update(socket, :open, &MapSet.delete(&1, sector))},
      else: {:noreply, open_sector(socket, sector)}
  end

  def handle_event("toggle_all", _params, socket) do
    %{open: open, sectors: sectors} = socket.assigns
    all = sectors |> Map.keys() |> MapSet.new()
    {:noreply, assign(socket, :open, if(MapSet.equal?(open, all), do: MapSet.new(), else: all))}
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

  # Evento forjado, ou de um formulário que já fechou: não há o que fazer.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(:tasks_changed, socket), do: {:noreply, load_board(socket)}

  # ---------------------------------------------------------------- Auxiliares

  # Busca de novo: a tarefa pode ter mudado de setor ou sumido com o formulário aberto.
  defp save_changes(user, id, params) do
    case Tasks.get_task(id) do
      nil -> {:error, :not_found}
      task -> Tasks.update_task(user, task, params)
    end
  end

  defp load_board(socket) do
    tasks = Enum.group_by(Tasks.list_tasks(socket.assigns.filter), & &1.sector)
    assign(socket, tasks: tasks, today: Clock.today())
  end

  defp open_sector(socket, sector) when is_map_key(socket.assigns.sectors, sector),
    do: update(socket, :open, &MapSet.put(&1, sector))

  defp open_sector(socket, _unknown), do: socket

  defp assign_form(socket, changeset) do
    sector = Ecto.Changeset.get_field(changeset, :sector)

    assign(socket,
      form: to_form(changeset, as: :tarefa),
      errors:
        if(changeset.action, do: UfvisionWeb.FormErrors.messages(changeset, @labels), else: []),
      people: people(sector, changeset.data)
    )
  end

  defp people(nil, _task), do: []

  # O responsável atual entra na lista mesmo se já saiu do setor: sem ele, salvar
  # qualquer outra mudança deixaria a tarefa sem responsável.
  defp people(sector, %Task{sector: sector, assignee: %Accounts.User{} = assignee}),
    do: Enum.uniq_by(Accounts.list_users_in(sector) ++ [assignee], & &1.id)

  defp people(sector, _task), do: Accounts.list_users_in(sector)

  defp close(socket, kind, message) do
    socket |> put_flash(kind, message) |> push_patch(to: board_path(socket.assigns.filter))
  end

  defp denied(socket),
    do: close(socket, :error, "Tarefa não encontrada ou sem permissão para alterá-la.")

  # ------------------------------------------------------------- Para o template

  defp board_path(filter), do: ~p"/tarefas?#{[setor: filter_param(filter)]}"

  defp new_path(filter, sector \\ nil),
    do:
      ~p"/tarefas/nova?#{[setor: filter_param(filter)] ++ if(sector, do: [para: sector], else: [])}"

  defp task_path(task, filter), do: ~p"/tarefas/#{task.id}?#{[setor: filter_param(filter)]}"

  # Os cards da tela: só o do filtro, ou todos, com o da própria pessoa primeiro.
  defp shown_sectors(sectors, nil, user) do
    sectors |> Map.values() |> Enum.sort_by(&{&1.name != user.sector, &1.name})
  end

  defp shown_sectors(sectors, filter, _user), do: [sectors[filter]]

  defp summary(tasks, today) do
    count = fn status -> Enum.count(tasks, &(&1.status == status)) end
    {done, total} = {count.(:done), length(tasks)}

    %{
      total: total,
      todo: count.(:todo),
      doing: count.(:doing),
      done: done,
      late: Enum.count(tasks, &late?(&1, today)),
      percent: if(total == 0, do: 0, else: round(done * 100 / total))
    }
  end

  defp late?(%Task{status: :done}, _today), do: false
  defp late?(%Task{due_on: nil}, _today), do: false
  defp late?(%Task{due_on: due_on}, today), do: Date.before?(due_on, today)

  # Id de HTML para o setor: "Mecânica" -> "Mecanica".
  defp slug(name) do
    name
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace(~r/[^\w]+/, "-")
  end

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

  # -------------------------------------------------------------- Card do setor

  attr :sector, Sector, required: true
  attr :tasks, :list, required: true
  attr :today, Date, required: true

  defp resumo(assigns) do
    icon = Enum.find(UfvisionWeb.PageHTML.setores(), &(&1.nome == assigns.sector.name))
    assigns = assign(assigns, icon: icon, summary: summary(assigns.tasks, assigns.today))

    ~H"""
    <span class="setor-card__icone" aria-hidden="true">
      <UfvisionWeb.PageHTML.setor_icone :if={@icon} nome={@icon.icone} />
      {if !@icon, do: String.first(@sector.name)}
    </span>
    <span class="setor-card__nome">{@sector.name}</span>
    <span class="setor-card__contagem">
      <span :if={@summary.total == 0}>Nenhuma tarefa</span>
      <span :if={@summary.total > 0}><strong>{@summary.todo}</strong> a fazer</span>
      <span :if={@summary.total > 0}><strong>{@summary.doing}</strong> em andamento</span>
      <span :if={@summary.late > 0} class="prazo prazo--atrasado">
        {@summary.late} {if @summary.late == 1, do: "atrasada", else: "atrasadas"}
      </span>
    </span>
    <span class="setor-card__progresso">
      <span class="setor-card__barra"><span style={"width: #{@summary.percent}%"}></span></span>
      <span :if={@summary.total > 0}>{@summary.done} de {@summary.total} concluídas</span>
    </span>
    """
  end

  attr :sector, Sector, required: true
  attr :tasks, :list, required: true
  attr :columns, :list, required: true
  attr :today, Date, required: true
  attr :filter, :string, required: true
  attr :can_move, :boolean, required: true

  defp quadro(assigns) do
    assigns =
      assign(assigns,
        by_status: Enum.group_by(assigns.tasks, & &1.status),
        slug: slug(assigns.sector.name)
      )

    ~H"""
    <div class="quadro">
      <section :for={{status, label} <- @columns} class={["coluna", "coluna--#{status}"]}>
        <h3 class="coluna__titulo" id={"titulo-#{@slug}-#{status}"}>
          {label} <span class="coluna__total">{length(@by_status[status] || [])}</span>
        </h3>
        <ol
          class="coluna__lista"
          id={"coluna-#{@slug}-#{status}"}
          aria-labelledby={"titulo-#{@slug}-#{status}"}
          phx-hook="Quadro"
          data-grupo={@slug}
          data-status={status}
          data-vazio={if @can_move, do: "Solte um cartão aqui", else: "Nada por aqui"}
        >
          <.cartao
            :for={task <- @by_status[status] || []}
            :key={task.id}
            task={task}
            sector={@sector}
            columns={@columns}
            today={@today}
            filter={@filter}
            can_move={@can_move}
          />
        </ol>
      </section>
    </div>
    """
  end

  attr :task, Task, required: true
  attr :sector, Sector, required: true
  attr :columns, :list, required: true
  attr :today, Date, required: true
  attr :filter, :string, required: true
  attr :can_move, :boolean, required: true

  defp cartao(assigns) do
    {previous, next} = neighbors(assigns.task.status)
    assigns = assign(assigns, previous: previous, next: next)

    ~H"""
    <li
      id={"tarefa-#{@task.id}"}
      data-id={@task.id}
      class={["tarefa", !@can_move && "tarefa--fixa", @task.status == :done && "tarefa--feita"]}
    >
      <.link patch={task_path(@task, @filter)} class="tarefa__titulo" draggable="false">
        {@task.title}
      </.link>
      <p :if={@task.description} class="tarefa__resumo">{@task.description}</p>
      <div class="tarefa__rodape">
        <.avatar :if={@task.assignee} user={@task.assignee} sector={@sector} />
        <span :if={!@task.assignee} class="avatar avatar--vazio" title="Sem responsável">
          <span class="sr-only">Sem responsável</span>
        </span>
        <.prazo :if={@task.due_on} task={@task} today={@today} />
        <div :if={@can_move} class="tarefa__botoes">
          <.botao_mover
            :if={@previous}
            task={@task}
            status={@previous}
            label={@columns[@previous]}
            arrow="←"
          />
          <.botao_mover
            :if={@next}
            task={@task}
            status={@next}
            label={@columns[@next]}
            arrow="→"
          />
        </div>
      </div>
    </li>
    """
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

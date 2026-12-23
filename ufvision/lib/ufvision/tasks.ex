defmodule Ufvision.Tasks do
  @moduledoc """
  Contexto do quadro de tarefas (Kanban) dos setores.

  Regras:

    * Todos da equipe veem as tarefas de todos os setores.
    * O membro cria e move tarefas do PRÓPRIO setor; o capitão de setor também
      edita e exclui as do seu, e cria e move as da Capitania; o capitão geral
      faz tudo em qualquer setor.
    * O orientador só acompanha.
    * O responsável é sempre alguém do setor da tarefa.
    * Toda mudança é avisada por PubSub (`subscribe/0`), para os quadros abertos
      se atualizarem sozinhos.
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Clock, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Tasks.Task

  @topic "tasks"

  @doc "Quem assina recebe `:tasks_changed` a cada mudança no quadro."
  def subscribe, do: Phoenix.PubSub.subscribe(Ufvision.PubSub, @topic)

  # ---------------------------------------------------------------- Permissões

  @doc "Criar e mover tarefas do setor `sector`."
  def can_contribute?(%User{role: :captain}, _sector), do: true
  def can_contribute?(%User{} = user, sector), do: sector in Accounts.sectors_of(user)

  @doc "Criar tarefas em algum setor."
  def can_create?(%User{} = user), do: Accounts.sectors_of(user) != []

  @doc "Editar e excluir tarefas do setor `sector`."
  def can_manage?(%User{role: :captain}, _sector), do: true
  def can_manage?(%User{role: :sector_head, sector: sector}, sector), do: true
  def can_manage?(%User{}, _sector), do: false

  # ----------------------------------------------------------------- Consultas

  @doc "Tarefas na ordem do quadro. `sector` nil traz as de todos os setores."
  def list_tasks(sector \\ nil) do
    from(t in for_sector(sector), order_by: [t.position, t.id]) |> Repo.all()
  end

  @doc "Tarefas com prazo de `first` a `last`, na ordem dos prazos. `sector` nil: todas."
  def list_due(sector, %Date{} = first, %Date{} = last) do
    from(t in for_sector(sector),
      where: t.due_on >= ^first and t.due_on <= ^last,
      order_by: [t.due_on, t.id]
    )
    |> Repo.all()
  end

  defp for_sector(nil), do: from(t in Task, preload: :assignee)
  defp for_sector(sector), do: from(t in for_sector(nil), where: t.sector == ^sector)

  @doc "Tarefa por id (com responsável e criador), ou `nil`."
  def get_task(id) do
    Repo.one(from t in Task, where: t.id == ^id, preload: [:assignee, :creator])
  end

  def change_task(%Task{} = task, attrs \\ %{}), do: Task.changeset(task, attrs)

  # ------------------------------------------------------------------ Comandos

  @doc """
  Cria uma tarefa no fim da coluna "A fazer". O setor escolhido
  só vale se a pessoa participa dele; senão, a tarefa vai para o setor dela.
  """
  def create_task(%User{} = actor, attrs, today \\ Clock.today()) do
    if can_create?(actor) do
      %Task{creator_id: actor.id, position: next_position(:todo)}
      |> Task.changeset(restrict_sector(attrs, actor), today)
      |> validate_assignee()
      |> Repo.insert()
      |> notify()
    else
      {:error, :forbidden}
    end
  end

  @doc "Edita a tarefa. `{:error, :forbidden}` para quem não gerencia o setor dela."
  def update_task(%User{} = actor, %Task{} = task, attrs, today \\ Clock.today()) do
    if can_manage?(actor, task.sector) do
      task
      |> Task.changeset(restrict_sector(attrs, actor), today)
      |> validate_assignee()
      |> Repo.update(stale_error_field: :title, stale_error_message: "a tarefa foi excluída")
      |> notify()
    else
      {:error, :forbidden}
    end
  end

  def delete_task(%User{} = actor, %Task{id: id} = task) do
    # Busca de novo: a tarefa pode ter mudado de setor com a tela aberta.
    current = Repo.get(Task, id)

    cond do
      # outra pessoa excluiu antes; o resultado é o mesmo
      is_nil(current) -> {:ok, task}
      can_manage?(actor, current.sector) -> current |> Repo.delete(allow_stale: true) |> notify()
      true -> {:error, :forbidden}
    end
  end

  @doc """
  Move a tarefa para a coluna `status`, logo antes da tarefa `before_id` (`nil`
  ou uma tarefa que saiu da coluna: vai para o fim).

  A referência é um cartão, e não um índice, porque quem filtra o quadro por
  setor não enxerga todos os cartões da coluna.
  """
  def move_task(%User{} = actor, id, status, before_id \\ nil) do
    if status in Task.statuses() do
      Repo.transaction(fn ->
        # Trava única do quadro: dois movimentos ao mesmo tempo não embaralham a ordem.
        Repo.query!("SELECT pg_advisory_xact_lock(hashtext('ufvision.tasks'))")
        task = Repo.get(Task, id)

        cond do
          is_nil(task) -> Repo.rollback(:not_found)
          not can_contribute?(actor, task.sector) -> Repo.rollback(:forbidden)
          true -> place(task, status, before_id)
        end
      end)
      |> notify()
    else
      {:error, :not_found}
    end
  end

  defp place(task, status, before_id) do
    others =
      Repo.all(
        from t in Task,
          where: t.status == ^status and t.id != ^task.id,
          order_by: [t.position, t.id],
          select: {t.id, t.position}
      )

    index = Enum.find_index(others, fn {id, _} -> id == before_id end) || length(others)

    others
    |> List.insert_at(index, {task.id, nil})
    |> Enum.with_index()
    |> Enum.each(fn {{id, old_position}, position} ->
      if id != task.id and old_position != position do
        Repo.update_all(from(t in Task, where: t.id == ^id), set: [position: position])
      end
    end)

    task
    |> Ecto.Changeset.change(
      status: status,
      position: index,
      completed_at: completed_at(task, status)
    )
    |> Repo.update!()
  end

  # Reordenar dentro de "Concluído" não muda a data da entrega.
  defp completed_at(%Task{status: :done, completed_at: completed_at}, :done), do: completed_at
  defp completed_at(_task, :done), do: DateTime.utc_now(:second)
  defp completed_at(_task, _status), do: nil

  # ---------------------------------------------------------------- Auxiliares

  defp restrict_sector(attrs, %User{role: :captain}), do: attrs

  defp restrict_sector(attrs, %User{} = actor) do
    if attrs["sector"] in Accounts.sectors_of(actor),
      do: attrs,
      else: Map.put(attrs, "sector", actor.sector)
  end

  # Só confere o que mudou: quem saiu do setor continua responsável pelo que já era seu.
  defp validate_assignee(changeset) do
    changed? = Enum.any?([:assignee_id, :sector], &is_map_key(changeset.changes, &1))
    assignee_id = Ecto.Changeset.get_field(changeset, :assignee_id)
    known? = not Keyword.has_key?(changeset.errors, :assignee_id)
    assignee = if(changed? && known? && assignee_id, do: Accounts.get_user(assignee_id))

    sector = Ecto.Changeset.get_field(changeset, :sector)

    cond do
      is_nil(assignee) ->
        changeset

      not Accounts.active?(assignee) ->
        Ecto.Changeset.add_error(changeset, :assignee_id, "não está mais na equipe")

      sector not in Accounts.sectors_of(assignee) ->
        Ecto.Changeset.add_error(changeset, :assignee_id, "não é do setor da tarefa")

      true ->
        changeset
    end
  end

  defp next_position(status) do
    (Repo.aggregate(from(t in Task, where: t.status == ^status), :max, :position) || -1) + 1
  end

  defp notify({:ok, _} = result) do
    Phoenix.PubSub.broadcast(Ufvision.PubSub, @topic, :tasks_changed)
    result
  end

  defp notify(error), do: error
end

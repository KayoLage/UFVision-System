defmodule Ufvision.Tasks do
  @moduledoc """
  Contexto do quadro de tarefas (Kanban) dos setores.

  Regras:

    * Todos da equipe veem as tarefas de todos os setores.
    * O membro cria e move tarefas do PRÓPRIO setor; o chefe de setor também
      edita e exclui as do seu; o capitão faz tudo em qualquer setor.
    * O responsável é sempre alguém do setor da tarefa.
    * Toda mudança é avisada por PubSub (`subscribe/0`), para os quadros abertos
      se atualizarem sozinhos.
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Tasks.Task

  @topic "tasks"

  @doc "Quem assina recebe `:tasks_changed` a cada mudança no quadro."
  def subscribe, do: Phoenix.PubSub.subscribe(Ufvision.PubSub, @topic)

  # ---------------------------------------------------------------- Permissões

  @doc "Criar e mover tarefas do setor `sector`."
  def can_contribute?(%User{role: :captain}, _sector), do: true
  def can_contribute?(%User{sector: sector}, sector), do: true
  def can_contribute?(%User{}, _sector), do: false

  @doc "Editar e excluir tarefas do setor `sector`."
  def can_manage?(%User{role: :captain}, _sector), do: true
  def can_manage?(%User{role: :sector_head, sector: sector}, sector), do: true
  def can_manage?(%User{}, _sector), do: false

  # ----------------------------------------------------------------- Consultas

  @doc "Tarefas na ordem do quadro. `sector` nil traz as de todos os setores."
  def list_tasks(sector \\ nil) do
    query = from t in Task, order_by: [t.position, t.id], preload: :assignee
    query = if sector, do: where(query, sector: ^sector), else: query
    Repo.all(query)
  end

  @doc "Tarefa por id (com responsável e criador), ou `nil`."
  def get_task(id) do
    Repo.one(from t in Task, where: t.id == ^id, preload: [:assignee, :creator])
  end

  def change_task(%Task{} = task, attrs \\ %{}), do: Task.changeset(task, attrs)

  # ------------------------------------------------------------------ Comandos

  @doc """
  Cria uma tarefa no fim da coluna "A fazer". Só o capitão escolhe o setor; para
  os demais vale o próprio, não importa o que o formulário envie.
  """
  def create_task(%User{} = actor, attrs) do
    %Task{creator_id: actor.id, position: next_position(:todo)}
    |> Task.changeset(restrict_sector(attrs, actor))
    |> validate_assignee()
    |> Repo.insert()
    |> notify()
  end

  @doc "Edita a tarefa. `{:error, :forbidden}` para quem não gerencia o setor dela."
  def update_task(%User{} = actor, %Task{} = task, attrs) do
    if can_manage?(actor, task.sector) do
      task
      |> Task.changeset(restrict_sector(attrs, actor))
      |> validate_assignee()
      |> Repo.update(stale_error_field: :title, stale_error_message: "a tarefa foi excluída")
      |> notify()
    else
      {:error, :forbidden}
    end
  end

  def delete_task(%User{} = actor, %Task{} = task) do
    if can_manage?(actor, task.sector) do
      # allow_stale: outra pessoa pode ter excluído antes; o resultado é o mesmo
      task |> Repo.delete(allow_stale: true) |> notify()
    else
      {:error, :forbidden}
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

    task |> Ecto.Changeset.change(status: status, position: index) |> Repo.update!()
  end

  # ---------------------------------------------------------------- Auxiliares

  defp restrict_sector(attrs, %User{role: :captain}), do: attrs
  defp restrict_sector(attrs, %User{sector: sector}), do: Map.put(attrs, "sector", sector)

  defp validate_assignee(changeset) do
    assignee_id = Ecto.Changeset.get_field(changeset, :assignee_id)
    assignee = assignee_id && Accounts.get_user(assignee_id)

    if assignee && assignee.sector != Ecto.Changeset.get_field(changeset, :sector),
      do: Ecto.Changeset.add_error(changeset, :assignee_id, "não é do setor da tarefa"),
      else: changeset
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

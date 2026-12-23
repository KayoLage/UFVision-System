defmodule Ufvision.TasksTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Tasks
  alias Ufvision.Tasks.Task

  setup do
    %{
      captain: user_fixture(%{role: :captain, sector: "Capitania"}),
      head: user_fixture(%{role: :sector_head, sector: "Software"}),
      member: user_fixture(%{sector: "Software"}),
      outsider: user_fixture(%{role: :sector_head, sector: "Mecânica"})
    }
  end

  defp task_fixture(actor, attrs \\ %{}) do
    {:ok, task} = Tasks.create_task(actor, Map.merge(%{"title" => "Calibrar câmera"}, attrs))
    task
  end

  defp column(status), do: for(t <- Tasks.list_tasks(), t.status == status, do: t.title)

  describe "create_task/2" do
    test "membro cria no próprio setor, mesmo forjando outro", %{member: member} do
      task = task_fixture(member, %{"sector" => "Mecânica", "status" => "done"})

      assert task.sector == "Software"
      assert task.status == :todo
      assert task.creator_id == member.id
    end

    test "capitão escolhe o setor, que precisa existir", %{captain: captain} do
      assert task_fixture(captain, %{"sector" => "Hardware"}).sector == "Hardware"

      assert {:error, changeset} =
               Tasks.create_task(captain, %{"title" => "Teste", "sector" => "Inexistente"})

      assert errors_on(changeset) == %{sector: ["não existe"]}
    end

    test "valida o título, ignorando espaços", %{member: member} do
      for title <- ["", "  a  ", String.duplicate("x", 121)] do
        assert {:error, changeset} = Tasks.create_task(member, %{"title" => title})
        assert %{title: [_ | _]} = errors_on(changeset)
      end
    end

    test "o responsável precisa ser do setor", ctx do
      assert task_fixture(ctx.head, %{"assignee_id" => ctx.member.id}).assignee_id ==
               ctx.member.id

      assert {:error, changeset} =
               Tasks.create_task(ctx.head, %{
                 "title" => "Teste",
                 "assignee_id" => ctx.outsider.id
               })

      assert errors_on(changeset) == %{assignee_id: ["não é do setor da tarefa"]}
    end
  end

  describe "update_task/3 e delete_task/2" do
    test "só o chefe do setor e o capitão", ctx do
      task = task_fixture(ctx.member)

      for actor <- [ctx.member, ctx.outsider] do
        assert {:error, :forbidden} = Tasks.update_task(actor, task, %{"title" => "Outro"})
        assert {:error, :forbidden} = Tasks.delete_task(actor, task)
      end

      assert {:ok, %Task{title: "Do chefe"}} =
               Tasks.update_task(ctx.head, task, %{"title" => "Do chefe"})

      assert {:ok, _} = Tasks.delete_task(ctx.captain, task)
      assert Tasks.get_task(task.id) == nil
    end

    test "o chefe não transfere a tarefa de setor; o capitão sim", ctx do
      task = task_fixture(ctx.member)

      {:ok, task} = Tasks.update_task(ctx.head, task, %{"sector" => "Mecânica"})
      assert task.sector == "Software"

      {:ok, task} = Tasks.update_task(ctx.captain, task, %{"sector" => "Mecânica"})
      assert task.sector == "Mecânica"
    end

    test "não exclui a tarefa que mudou de setor com a tela aberta", ctx do
      old = task_fixture(ctx.member)
      {:ok, _} = Tasks.update_task(ctx.captain, old, %{"sector" => "Mecânica"})

      assert {:error, :forbidden} = Tasks.delete_task(ctx.head, old)
      assert Tasks.get_task(old.id)
    end

    test "quem saiu do setor continua responsável até alguém trocar", ctx do
      task = task_fixture(ctx.head, %{"assignee_id" => ctx.member.id})
      ctx.member |> Ecto.Changeset.change(sector: "Hardware") |> Repo.update!()

      {:ok, task} = Tasks.update_task(ctx.head, task, %{"title" => "Outro nome"})
      assert task.assignee_id == ctx.member.id

      assert {:error, _} = Tasks.update_task(ctx.captain, task, %{"sector" => "Mecânica"})
    end

    test "quem saiu da equipe segue nas tarefas que tinha, mas não recebe outras", ctx do
      own = task_fixture(ctx.captain, %{"sector" => "Software", "assignee_id" => ctx.member.id})
      other = task_fixture(ctx.captain, %{"sector" => "Software"})
      {:ok, _} = Ufvision.Accounts.deactivate_user_by(ctx.captain, ctx.member, ctx.member.name)

      assert {:ok, task} = Tasks.update_task(ctx.captain, own, %{"title" => "Outro título"})
      assert task.assignee_id == ctx.member.id

      assert {:error, changeset} =
               Tasks.update_task(ctx.captain, other, %{"assignee_id" => ctx.member.id})

      assert %{assignee_id: ["não está mais na equipe"]} = errors_on(changeset)
    end

    test "tarefa excluída por outra pessoa não estoura erro", ctx do
      task = task_fixture(ctx.member)
      {:ok, _} = Tasks.delete_task(ctx.head, task)

      assert {:ok, _} = Tasks.delete_task(ctx.head, task)
      assert {:error, %Ecto.Changeset{}} = Tasks.update_task(ctx.head, task, %{"title" => "Novo"})
    end
  end

  test "o capitão de um setor cria, move e assume tarefas da Capitania", ctx do
    attrs = %{"sector" => "Capitania", "assignee_id" => ctx.head.id}
    task = task_fixture(ctx.head, attrs)
    assert task.sector == "Capitania"
    assert {:ok, _} = Tasks.move_task(ctx.outsider, task.id, :doing)
    assert {:error, :forbidden} = Tasks.move_task(ctx.member, task.id, :done)
    assert {:error, :forbidden} = Tasks.delete_task(ctx.head, task)
  end

  describe "move_task/4" do
    setup %{member: member} do
      [a, b, c] = for title <- ~w(AAA BBB CCC), do: task_fixture(member, %{"title" => title})
      %{a: a, b: b, c: c}
    end

    test "reordena dentro da coluna", %{member: member, a: a, c: c} do
      assert column(:todo) == ~w(AAA BBB CCC)
      {:ok, _} = Tasks.move_task(member, c.id, :todo, a.id)
      assert column(:todo) == ~w(CCC AAA BBB)
      {:ok, _} = Tasks.move_task(member, c.id, :todo)
      assert column(:todo) == ~w(AAA BBB CCC)
    end

    test "muda de coluna, antes de um cartão ou no fim", %{member: member, a: a, b: b, c: c} do
      {:ok, _} = Tasks.move_task(member, a.id, :doing)
      {:ok, _} = Tasks.move_task(member, c.id, :doing, a.id)
      # b não está em :doing, então a referência não vale: vai para o fim
      {:ok, moved} = Tasks.move_task(member, b.id, :doing, b.id)

      assert moved.status == :doing
      assert column(:todo) == []
      assert column(:doing) == ~w(CCC AAA BBB)
    end

    test "guarda quando foi concluída, e apaga se voltar", %{member: member, a: a, b: b} do
      {:ok, _} = Tasks.move_task(member, b.id, :done)
      {:ok, done} = Tasks.move_task(member, a.id, :done)
      assert %DateTime{} = done.completed_at

      Repo.update!(Ecto.Changeset.change(done, completed_at: ~U[2026-01-01 12:00:00Z]))
      {:ok, reordered} = Tasks.move_task(member, a.id, :done, b.id)
      assert reordered.completed_at == ~U[2026-01-01 12:00:00Z]

      {:ok, back} = Tasks.move_task(member, a.id, :doing)
      assert back.completed_at == nil
    end

    test "recusa outro setor, tarefa inexistente e coluna inválida", ctx do
      assert {:error, :forbidden} = Tasks.move_task(ctx.outsider, ctx.a.id, :done)
      assert {:error, :not_found} = Tasks.move_task(ctx.member, 0, :done)
      assert {:error, :not_found} = Tasks.move_task(ctx.member, ctx.a.id, nil)
      assert {:ok, _} = Tasks.move_task(ctx.captain, ctx.a.id, :done)
    end
  end

  test "excluir a pessoa responsável mantém a tarefa", %{head: head, member: member} do
    task = task_fixture(head, %{"assignee_id" => member.id})
    Repo.delete!(member)
    assert Tasks.get_task(task.id).assignee == nil
  end
end

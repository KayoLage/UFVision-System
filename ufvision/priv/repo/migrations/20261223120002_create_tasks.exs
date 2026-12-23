defmodule Ufvision.Repo.Migrations.CreateTasks do
  use Ecto.Migration

  def change do
    create table(:tasks) do
      add :title, :string, null: false
      add :description, :text
      # Ecto.Enum grava como texto: "todo" | "doing" | "done"
      add :status, :string, null: false, default: "todo"
      # ordem do cartão dentro da coluna
      add :position, :integer, null: false
      add :due_on, :date

      add :sector,
          references(:sectors, column: :name, type: :string, on_update: :update_all),
          null: false

      # A tarefa sobrevive se a conta do responsável ou do criador for removida.
      add :assignee_id, references(:users, on_delete: :nilify_all)
      add :creator_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:tasks, [:status, :position])
    create index(:tasks, [:sector])
    create index(:tasks, [:assignee_id])
  end
end

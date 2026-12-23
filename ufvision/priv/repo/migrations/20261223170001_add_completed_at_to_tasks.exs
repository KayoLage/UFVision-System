defmodule Ufvision.Repo.Migrations.AddCompletedAtToTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      add :completed_at, :utc_datetime
    end

    # O melhor palpite para as já concluídas é a última mudança delas.
    execute("UPDATE tasks SET completed_at = updated_at WHERE status = 'done'", "")

    create index(:tasks, [:completed_at])
  end
end

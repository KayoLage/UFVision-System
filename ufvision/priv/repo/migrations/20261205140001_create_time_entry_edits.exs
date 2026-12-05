defmodule Ufvision.Repo.Migrations.CreateTimeEntryEdits do
  use Ecto.Migration

  def change do
    # Auditoria: toda correção/criação manual de registro de ponto fica aqui,
    # com quem fez, quando, o antes/depois e a justificativa obrigatória.
    create table(:time_entry_edits) do
      add :time_entry_id, references(:time_entries, on_delete: :delete_all), null: false
      # Se o editor for removido, o histórico permanece (editor vira nulo).
      add :editor_id, references(:users, on_delete: :nilify_all)
      add :action, :string, null: false
      add :reason, :text, null: false
      add :old_clock_in_at, :utc_datetime
      add :old_clock_out_at, :utc_datetime
      add :new_clock_in_at, :utc_datetime, null: false
      add :new_clock_out_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:time_entry_edits, [:time_entry_id])
  end
end

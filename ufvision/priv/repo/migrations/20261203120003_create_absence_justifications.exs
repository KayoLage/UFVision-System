defmodule Ufvision.Repo.Migrations.CreateAbsenceJustifications do
  use Ecto.Migration

  def change do
    create table(:absence_justifications) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :meeting_date, :date, null: false
      add :reason, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:absence_justifications, [:user_id])
  end
end

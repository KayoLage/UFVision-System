defmodule Ufvision.Repo.Migrations.CreateMeetings do
  use Ecto.Migration

  def change do
    create table(:meetings) do
      add :title, :string, null: false
      add :starts_at, :utc_datetime, null: false
      add :duration_minutes, :integer, null: false
      add :location, :string
      add :agenda, :text
      add :creator_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:meetings, [:starts_at])

    # Setores convidados. Reunião geral = todos os setores.
    create table(:meeting_sectors, primary_key: false) do
      add :meeting_id, references(:meetings, on_delete: :delete_all), primary_key: true

      add :sector,
          references(:sectors, column: :name, type: :string, on_update: :update_all),
          primary_key: true
    end

    create index(:meeting_sectors, [:sector])

    # A data continua gravada na justificativa: ela sobrevive se a reunião for cancelada.
    alter table(:absence_justifications) do
      add :meeting_id, references(:meetings, on_delete: :nilify_all)
    end

    create unique_index(:absence_justifications, [:user_id, :meeting_id])
    create index(:absence_justifications, [:meeting_id])
  end
end

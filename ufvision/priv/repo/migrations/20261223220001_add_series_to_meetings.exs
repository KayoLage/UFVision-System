defmodule Ufvision.Repo.Migrations.AddSeriesToMeetings do
  use Ecto.Migration

  # Cada data de uma reunião que se repete é uma linha; `series_id` junta todas.
  def change do
    alter table(:meetings) do
      add :series_id, :uuid
      add :repeats, :string
    end

    create index(:meetings, [:series_id])
  end
end

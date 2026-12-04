defmodule Ufvision.Repo.Migrations.CreateTimeEntries do
  use Ecto.Migration

  def change do
    create table(:time_entries) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :clock_in_at, :utc_datetime, null: false
      # nil = ainda está na sede
      add :clock_out_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index(:time_entries, [:user_id, :clock_in_at])

    # Regra de negócio garantida pelo BANCO: no máximo 1 registro aberto por usuário.
    create unique_index(:time_entries, [:user_id],
             where: "clock_out_at IS NULL",
             name: :time_entries_one_open_per_user_index
           )

    create constraint(:time_entries, :clock_out_after_clock_in,
             check: "clock_out_at IS NULL OR clock_out_at >= clock_in_at"
           )
  end
end

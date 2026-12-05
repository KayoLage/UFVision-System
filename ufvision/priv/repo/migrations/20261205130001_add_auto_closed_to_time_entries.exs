defmodule Ufvision.Repo.Migrations.AddAutoClosedToTimeEntries do
  use Ecto.Migration

  def change do
    alter table(:time_entries) do
      # true = o membro esqueceu de bater a saída e o sistema fechou o registro
      add :auto_closed, :boolean, null: false, default: false
    end
  end
end

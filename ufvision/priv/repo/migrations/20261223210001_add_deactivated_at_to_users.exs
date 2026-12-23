defmodule Ufvision.Repo.Migrations.AddDeactivatedAtToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :deactivated_at, :utc_datetime
    end

    # Quem sai da equipe deixa o cargo: a conta desativada é sempre de membro.
    create constraint(:users, :users_deactivated_without_position,
             check: "deactivated_at IS NULL OR role = 'member'"
           )
  end
end

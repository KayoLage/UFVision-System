defmodule Ufvision.Repo.Migrations.AddMustChangePasswordToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      # true = a senha atual é provisória (conta nova ou redefinida): o sistema
      # obriga a pessoa a criar uma nova antes de usar a área da equipe.
      add :must_change_password, :boolean, null: false, default: false
    end
  end
end

defmodule Ufvision.Repo.Migrations.AddRegistrationNumberToUsers do
  use Ecto.Migration

  # Matrícula na UFV: opcional, e de uma pessoa só.
  def change do
    alter table(:users) do
      add :registration_number, :string
    end

    create unique_index(:users, [:registration_number])
  end
end

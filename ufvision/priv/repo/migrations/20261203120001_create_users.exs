defmodule Ufvision.Repo.Migrations.CreateUsers do
  use Ecto.Migration

  def change do
    create table(:users) do
      add :name, :string, null: false
      add :email, :string, null: false
      add :password_hash, :string, null: false
      # Ecto.Enum grava como texto: "captain" | "sector_head" | "member"
      add :role, :string, null: false, default: "member"
      add :sector, :string, null: false

      timestamps(type: :utc_datetime)
    end

    # O e-mail é gravado sempre em minúsculas (ver User.changeset/2).
    create unique_index(:users, [:email])
  end
end

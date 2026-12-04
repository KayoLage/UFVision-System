defmodule Ufvision.Repo.Migrations.CreateContactMessages do
  use Ecto.Migration

  def change do
    create table(:contact_messages) do
      add :name, :string, null: false
      add :email, :string, null: false
      add :message, :text, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end
  end
end

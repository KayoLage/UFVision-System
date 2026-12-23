defmodule Ufvision.Repo.Migrations.CreateSelectionNotices do
  use Ecto.Migration

  def change do
    create table(:selection_notices) do
      add :title, :string, null: false
      add :description, :text
      add :opens_on, :date, null: false
      add :closes_on, :date, null: false
      add :notice_url, :string, size: 500, null: false
      add :apply_url, :string, size: 500

      timestamps(type: :utc_datetime)
    end
  end
end

defmodule Ufvision.Repo.Migrations.AddProfileToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :display_name, :string
      add :photo_version, :string
    end

    # Numa tabela à parte, para carregar uma pessoa não trazer a foto junto. No banco, e
    # não em arquivo, porque o disco da hospedagem é apagado a cada deploy.
    create table(:user_photos, primary_key: false) do
      add :user_id, references(:users, on_delete: :delete_all), primary_key: true
      add :content, :binary, null: false
      add :content_type, :string, null: false
    end
  end
end

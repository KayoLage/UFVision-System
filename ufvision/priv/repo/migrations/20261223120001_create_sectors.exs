defmodule Ufvision.Repo.Migrations.CreateSectors do
  use Ecto.Migration

  # O setor era texto livre em `users.sector`. Agora existe a tabela `sectors`,
  # com o NOME como chave: `user.sector` continua sendo o nome, sem precisar de
  # join/preload, e o banco recusa setor inexistente. Renomear um setor propaga
  # para quem o usa (ON UPDATE CASCADE).
  def up do
    create table(:sectors, primary_key: false) do
      add :name, :string, primary_key: true
      add :color, :string, null: false, default: "#5c6656"
    end

    execute """
    INSERT INTO sectors (name, color) VALUES
      ('Software', '#2f6fb0'),
      ('Capitania', '#8a6500'),
      ('Gestão', '#8e4a9e'),
      ('Mecânica', '#b5482a'),
      ('Hardware', '#1f7a6b')
    """

    # Junta variações de digitação dos cinco setores ("software ", "Mecanica").
    execute """
    UPDATE users u SET sector = s.name FROM sectors s
    WHERE u.sector <> s.name
      AND translate(lower(btrim(u.sector)), 'áàâãéêíóôõúç', 'aaaaeeiooouc')
        = translate(lower(s.name), 'áàâãéêíóôõúç', 'aaaaeeiooouc')
    """

    # Qualquer outro setor já em uso é preservado, com a cor padrão.
    execute "INSERT INTO sectors (name) SELECT DISTINCT sector FROM users ON CONFLICT DO NOTHING"

    alter table(:users) do
      modify :sector,
             references(:sectors, column: :name, type: :string, on_update: :update_all),
             null: false
    end
  end

  def down do
    drop constraint(:users, :users_sector_fkey)
    drop table(:sectors)
  end
end

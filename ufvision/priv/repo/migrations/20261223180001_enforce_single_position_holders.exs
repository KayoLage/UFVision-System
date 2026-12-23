defmodule Ufvision.Repo.Migrations.EnforceSinglePositionHolders do
  use Ecto.Migration

  # Um capitão geral e um capitão por setor, garantidos pelo banco. A conferência é
  # no fim da transação (DEFERRED), porque na substituição os dois ficam no cargo
  # por um instante.
  def up do
    # Bancos de antes da regra podem ter repetidos: fica quem já entrou no site e tem
    # a conta mais antiga; os outros viram membros, e o capitão geral pode realocá-los.
    execute """
    UPDATE users SET role = 'member'
    WHERE role IN ('captain', 'sector_head') AND id NOT IN (
      SELECT DISTINCT ON (role, CASE role WHEN 'sector_head' THEN sector END) id
      FROM users WHERE role IN ('captain', 'sector_head')
      ORDER BY role, CASE role WHEN 'sector_head' THEN sector END, must_change_password, id
    )
    """

    create constraint(:users, :users_one_captain,
             exclude: "btree (role WITH =) WHERE (role = 'captain') DEFERRABLE INITIALLY DEFERRED"
           )

    create constraint(:users, :users_one_head_per_sector,
             exclude:
               "btree (sector WITH =) WHERE (role = 'sector_head') DEFERRABLE INITIALLY DEFERRED"
           )
  end

  def down do
    drop constraint(:users, :users_one_captain)
    drop constraint(:users, :users_one_head_per_sector)
  end
end

defmodule Ufvision.Repo.Migrations.AddAdvisorRoleToUsers do
  use Ecto.Migration

  def up do
    alter table(:users) do
      modify :sector, :string, null: true
    end

    # O orientador, e só ele, não é de setor nenhum.
    create constraint(:users, :users_only_advisor_without_sector,
             check: "(role = 'advisor') = (sector IS NULL)"
           )

    deactivated_constraint("role IN ('member', 'advisor')")
  end

  def down do
    drop constraint(:users, :users_only_advisor_without_sector)
    execute "UPDATE users SET role = 'member', sector = 'Capitania' WHERE role = 'advisor'"

    alter table(:users) do
      modify :sector, :string, null: false
    end

    deactivated_constraint("role = 'member'")
  end

  defp deactivated_constraint(roles) do
    drop constraint(:users, :users_deactivated_without_position)

    create constraint(:users, :users_deactivated_without_position,
             check: "deactivated_at IS NULL OR #{roles}"
           )
  end
end

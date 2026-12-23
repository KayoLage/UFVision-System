defmodule Ufvision.Repo.Migrations.AddLocationToTimeEntries do
  use Ecto.Migration

  # Só a distância até a sede, nunca as coordenadas da pessoa.
  # clock_out_verified: true/false = saída batida pelo membro, perto ou não da
  # sede; nil = registro antigo, manual, corrigido ou fechado automaticamente.
  def change do
    alter table(:time_entries) do
      add :clock_in_distance_m, :integer
      add :clock_out_distance_m, :integer
      add :clock_out_verified, :boolean
    end
  end
end

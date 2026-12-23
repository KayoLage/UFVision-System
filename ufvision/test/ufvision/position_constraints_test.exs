defmodule Ufvision.PositionConstraintsTest do
  # async: false porque a conferência imediata espera as outras transações abertas.
  use Ufvision.DataCase, async: false

  import Ufvision.AccountsFixtures

  # Grava direto no banco, sem passar pelas regras de `Ufvision.Accounts`.
  defp insert_holders(positions) do
    for {role, sector} <- positions, do: user_fixture(%{role: role, sector: sector})
    Repo.query("SET CONSTRAINTS ALL IMMEDIATE")
  end

  test "o banco recusa dois capitães gerais" do
    assert {:error, %{postgres: %{constraint: "users_one_captain"}}} =
             insert_holders(captain: "Capitania", captain: "Capitania")
  end

  test "o banco recusa dois capitães do mesmo setor" do
    assert {:error, %{postgres: %{constraint: "users_one_head_per_sector"}}} =
             insert_holders(sector_head: "Software", sector_head: "Software")
  end

  test "um de cada cargo e vários membros do mesmo setor podem" do
    positions = [
      captain: "Capitania",
      sector_head: "Software",
      sector_head: "Mecânica",
      member: "Software",
      member: "Software"
    ]

    assert {:ok, _} = insert_holders(positions)
  end
end

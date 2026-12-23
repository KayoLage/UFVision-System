defmodule UfvisionWeb.UsuariosHTML do
  use UfvisionWeb, :html

  alias Ufvision.Accounts

  embed_templates "usuarios_html/*"

  @labels %{name: "Nome", email: "E-mail", role: "Cargo", sector: "Setor"}

  @doc "Cargos da Capitania: o capitão geral e o de cada setor, como {setor, rótulo}."
  def captaincies(sectors) do
    general = Accounts.captaincy()

    [
      {general, "Capitão Geral"}
      | for(%{name: name} <- sectors, name != general, do: {name, "Capitão #{name}"})
    ]
  end

  def error_messages(%Ecto.Changeset{} = changeset),
    do: UfvisionWeb.FormErrors.messages(changeset, @labels)
end

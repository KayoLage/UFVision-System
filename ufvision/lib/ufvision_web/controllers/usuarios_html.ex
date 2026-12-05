defmodule UfvisionWeb.UsuariosHTML do
  use UfvisionWeb, :html

  alias Ufvision.Accounts

  embed_templates "usuarios_html/*"

  @labels %{name: "Nome", email: "E-mail", role: "Cargo", sector: "Setor"}

  def error_messages(%Ecto.Changeset{} = changeset),
    do: UfvisionWeb.FormErrors.messages(changeset, @labels)
end

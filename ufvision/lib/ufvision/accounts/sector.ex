defmodule Ufvision.Accounts.Sector do
  @moduledoc """
  Setor da equipe. O nome é a própria chave, então `user.sector` e `task.sector`
  guardam o nome direto. `color` identifica o setor nas telas (texto branco
  precisa ser legível sobre ela).
  """
  use Ecto.Schema

  @primary_key {:name, :string, autogenerate: false}
  schema "sectors" do
    field :color, :string
  end
end

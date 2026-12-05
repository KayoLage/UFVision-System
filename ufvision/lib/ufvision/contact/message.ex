defmodule Ufvision.Contact.Message do
  @moduledoc "Mensagem enviada pelo formulário de contato da página inicial."
  use Ecto.Schema
  import Ecto.Changeset

  schema "contact_messages" do
    field :name, :string
    field :email, :string
    field :message, :string

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(message, attrs) do
    message
    |> cast(attrs, [:name, :email, :message])
    |> update_change(:name, &String.trim/1)
    |> update_change(:email, &(&1 |> String.trim() |> String.downcase()))
    |> update_change(:message, &String.trim/1)
    |> validate_required([:name, :email, :message], message: "é obrigatório")
    |> validate_format(:email, ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/, message: "e-mail inválido")
    |> validate_length(:name, max: 100, message: "use no máximo 100 caracteres")
    |> validate_length(:email, max: 160, message: "use no máximo 160 caracteres")
    |> validate_length(:message, max: 2000, message: "use no máximo 2000 caracteres")
  end
end

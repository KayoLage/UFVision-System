defmodule Ufvision.Contact do
  @moduledoc """
  Mensagens enviadas pelo formulário da página inicial. Qualquer pessoa envia;
  só o capitão lê e apaga.
  """
  import Ecto.Query, warn: false

  alias Ufvision.Accounts.User
  alias Ufvision.Contact.Message
  alias Ufvision.Repo

  def change_message(attrs \\ %{}) do
    Message.changeset(%Message{}, attrs)
  end

  def create_message(attrs) do
    %Message{}
    |> Message.changeset(attrs)
    |> Repo.insert()
  end

  def can_read?(%User{role: role}), do: role == :captain

  @doc "Mais recentes primeiro; vazio para quem não é capitão."
  def list_messages(%User{} = user) do
    if can_read?(user),
      do: Repo.all(from m in Message, order_by: [desc: m.inserted_at, desc: m.id]),
      else: []
  end

  @doc "`:ok` mesmo que a mensagem já tenha sido apagada, ou `{:error, :forbidden}`."
  def delete_message(%User{} = user, id) when is_integer(id) do
    if can_read?(user) do
      Repo.delete_all(from m in Message, where: m.id == ^id)
      :ok
    else
      {:error, :forbidden}
    end
  end
end

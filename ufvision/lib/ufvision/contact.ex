defmodule Ufvision.Contact do
  @moduledoc """
  Contexto de contato: guarda as mensagens enviadas pelo formulário público.

  Não há tela de leitura (por enquanto). `list_messages/0` serve para consultar
  pelo IEx/console; veja as instruções de consulta no passo a passo da Fase 7.
  """
  import Ecto.Query, warn: false

  alias Ufvision.Repo
  alias Ufvision.Contact.Message

  def change_message(attrs \\ %{}) do
    Message.changeset(%Message{}, attrs)
  end

  def create_message(attrs) do
    %Message{}
    |> Message.changeset(attrs)
    |> Repo.insert()
  end

  @doc "Mais recentes primeiro."
  def list_messages do
    Repo.all(from m in Message, order_by: [desc: m.inserted_at, desc: m.id])
  end
end

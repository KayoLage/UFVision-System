defmodule Ufvision.Absences.Justification do
  @moduledoc """
  Justificativa de falta em uma reunião.

  O `user_id` NÃO é aceito via `cast` de propósito: ele é definido pelo
  servidor a partir do usuário logado (evita que alguém justifique "em nome"
  de outro membro alterando o formulário).
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "absence_justifications" do
    field :meeting_date, :date
    field :reason, :string

    belongs_to :user, Ufvision.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(justification, attrs) do
    justification
    |> cast(attrs, [:meeting_date, :reason])
    |> update_change(:reason, &String.trim/1)
    |> validate_required([:meeting_date, :reason])
    |> validate_length(:reason, min: 10, max: 1000, message: "escreva pelo menos 10 caracteres")
    |> validate_not_in_future(:meeting_date)
  end

  # TODO (Fase 6): usar a data no fuso de Brasília em vez de UTC.
  defp validate_not_in_future(changeset, field) do
    validate_change(changeset, field, fn _, date ->
      if Date.compare(date, Date.utc_today()) == :gt do
        [{field, "a reunião não pode estar no futuro"}]
      else
        []
      end
    end)
  end
end

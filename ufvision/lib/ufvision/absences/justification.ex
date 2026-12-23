defmodule Ufvision.Absences.Justification do
  @moduledoc """
  Justificativa de falta em uma reunião.

  O `user_id` NÃO é aceito via `cast` de propósito: ele é definido pelo
  servidor a partir do usuário logado (evita que alguém justifique "em nome"
  de outro membro alterando o formulário).
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Ufvision.{Clock, DateLimits}

  schema "absence_justifications" do
    field :meeting_date, :date
    field :reason, :string

    belongs_to :user, Ufvision.Accounts.User
    # nil: reunião que não está no sistema (só a data) ou que foi cancelada depois
    belongs_to :meeting, Ufvision.Meetings.Meeting

    timestamps(type: :utc_datetime)
  end

  @doc """
  `now` existe para testar a regra "data não pode ser futura", que é avaliada
  pela data de Brasília (não pela data UTC).
  """
  def changeset(justification, attrs, now \\ DateTime.utc_now()) do
    justification
    |> cast(attrs, [:meeting_date, :reason])
    |> update_change(:reason, &String.trim/1)
    |> validate_required([:meeting_date, :reason], message: "é obrigatório")
    |> validate_length(:reason, min: 10, message: "escreva pelo menos 10 caracteres")
    |> validate_length(:reason, max: 1000, message: "use no máximo 1000 caracteres")
    |> validate_not_in_future(:meeting_date, now)
    |> DateLimits.validate_near(:meeting_date, Clock.today(now))
    |> unique_constraint(:meeting_id,
      name: :absence_justifications_user_id_meeting_id_index,
      message: "você já justificou a falta nesta reunião"
    )
  end

  defp validate_not_in_future(changeset, field, now) do
    today = Clock.today(now)

    validate_change(changeset, field, fn _field, date ->
      if Date.compare(date, today) == :gt do
        [{field, "a reunião não pode estar no futuro"}]
      else
        []
      end
    end)
  end
end

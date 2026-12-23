defmodule Ufvision.Meetings.Meeting do
  @moduledoc """
  Reunião da equipe, com os setores convidados.

  Os campos virtuais são o que o formulário edita: `starts_at_local` é o horário
  de Brasília do `<input type="datetime-local">` (no banco vai `starts_at`, em
  UTC), e `sector_names`, os setores marcados.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Ufvision.Accounts.{Sector, User}
  alias Ufvision.Clock

  schema "meetings" do
    field :title, :string
    field :starts_at, :utc_datetime
    field :duration_minutes, :integer, default: 60
    field :location, :string
    field :agenda, :string

    field :starts_at_local, :naive_datetime, virtual: true
    field :sector_names, {:array, :string}, virtual: true, default: []

    belongs_to :creator, User

    many_to_many :sectors, Sector,
      join_through: "meeting_sectors",
      join_keys: [meeting_id: :id, sector: :name],
      preload_order: [asc: :name],
      on_replace: :delete

    timestamps(type: :utc_datetime)
  end

  def changeset(meeting, attrs, now \\ DateTime.utc_now()) do
    meeting
    |> cast(attrs, [
      :title,
      :starts_at_local,
      :duration_minutes,
      :location,
      :agenda,
      :sector_names
    ])
    |> update_change(:title, &trim/1)
    |> update_change(:location, &trim/1)
    # o formulário manda um "" junto, para "nenhum marcado" também chegar aqui
    |> update_change(:sector_names, fn names -> Enum.reject(names || [], &(&1 in ["", nil])) end)
    |> validate_required([:title, :starts_at_local, :duration_minutes], message: "é obrigatório")
    |> validate_length(:title, min: 3, message: "use pelo menos 3 caracteres")
    |> validate_length(:title, max: 120, message: "use no máximo 120 caracteres")
    |> validate_length(:location, max: 200, message: "use no máximo 200 caracteres")
    |> validate_length(:agenda, max: 2000, message: "use no máximo 2000 caracteres")
    |> validate_number(:duration_minutes,
      greater_than_or_equal_to: 15,
      less_than_or_equal_to: 480,
      message: "deve ficar entre 15 minutos e 8 horas"
    )
    |> validate_sectors()
    |> put_starts_at(now)
  end

  defp validate_sectors(changeset) do
    if get_field(changeset, :sector_names) == [],
      do: add_error(changeset, :sector_names, "escolha pelo menos um setor"),
      else: changeset
  end

  # Só quando o horário muda: corrigir a pauta de uma reunião antiga é permitido.
  defp put_starts_at(changeset, now) do
    case fetch_change(changeset, :starts_at_local) do
      {:ok, %NaiveDateTime{} = local} ->
        starts_at = local |> Clock.local_to_utc() |> DateTime.truncate(:second)

        if DateTime.compare(starts_at, now) == :lt,
          do: add_error(changeset, :starts_at_local, "já passou"),
          else: put_change(changeset, :starts_at, starts_at)

      _ ->
        changeset
    end
  end

  defp trim(nil), do: nil
  defp trim(value), do: String.trim(value)
end

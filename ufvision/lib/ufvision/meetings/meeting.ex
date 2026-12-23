defmodule Ufvision.Meetings.Meeting do
  @moduledoc """
  Reunião da equipe, com os setores convidados.

  Os campos virtuais são o que o formulário edita: `starts_at_local` é o horário
  de Brasília digitado (no banco vai `starts_at`, em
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
    # presencial, online ou os dois; `location` e `link` só valem para cada um
    field :in_person, :boolean, default: true
    field :online, :boolean, default: false
    field :location, :string
    field :link, :string
    field :agenda, :string
    field :notes, :string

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
      :in_person,
      :online,
      :location,
      :link,
      :agenda,
      :notes,
      :sector_names
    ])
    |> update_change(:title, &trim/1)
    |> update_change(:location, &trim/1)
    |> update_change(:link, &normalize_link/1)
    # o formulário manda um "" junto, para "nenhum marcado" também chegar aqui
    |> update_change(:sector_names, fn names -> Enum.reject(names || [], &(&1 in ["", nil])) end)
    |> validate_required([:title, :starts_at_local, :duration_minutes], message: "é obrigatório")
    |> validate_length(:title, min: 3, message: "use pelo menos 3 caracteres")
    |> validate_length(:title, max: 120, message: "use no máximo 120 caracteres")
    |> validate_length(:location, max: 200, message: "use no máximo 200 caracteres")
    |> validate_length(:agenda, max: 2000, message: "use no máximo 2000 caracteres")
    |> validate_length(:notes, max: 1000, message: "use no máximo 1000 caracteres")
    |> validate_length(:link, max: 500, message: "use no máximo 500 caracteres")
    # só http(s): o link é clicável para a equipe toda
    |> validate_format(:link, ~r/\Ahttps?:\/\/\S+\z/, message: "deve começar com https://")
    |> validate_number(:duration_minutes,
      greater_than_or_equal_to: 15,
      less_than_or_equal_to: 480,
      message: "deve ficar entre 15 minutos e 8 horas"
    )
    |> validate_sectors()
    |> validate_place()
    |> put_starts_at(now)
  end

  defp validate_sectors(changeset) do
    if get_field(changeset, :sector_names) == [],
      do: add_error(changeset, :sector_names, "escolha pelo menos um setor"),
      else: changeset
  end

  defp validate_place(changeset) do
    in_person? = get_field(changeset, :in_person)
    online? = get_field(changeset, :online)

    changeset = if in_person?, do: changeset, else: put_change(changeset, :location, nil)
    changeset = if online?, do: changeset, else: drop_link(changeset)

    if in_person? || online?,
      do: changeset,
      else: add_error(changeset, :in_person, "marque presencial, online ou os dois")
  end

  # O link de uma reunião que não é online não conta, nem se for inválido.
  defp drop_link(changeset) do
    errors = Keyword.delete(changeset.errors, :link)

    put_change(%{changeset | errors: errors, valid?: errors == []}, :link, nil)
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

  # "meet.google.com/abc" também serve: ganha o https:// que falta.
  defp normalize_link(link) do
    link = trim(link)

    if link && link =~ ~r/\A[\w-]+(\.[\w-]+)+(\/\S*)?\z/, do: "https://" <> link, else: link
  end

  defp trim(nil), do: nil
  defp trim(value), do: String.trim(value)
end

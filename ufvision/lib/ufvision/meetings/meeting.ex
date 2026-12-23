defmodule Ufvision.Meetings.Meeting do
  @moduledoc """
  Reunião da equipe, com os setores convidados.

  Os campos virtuais são o que o formulário edita: `starts_at_local` é o horário
  de Brasília digitado (no banco vai `starts_at`, em
  UTC), e `sector_names`, os setores marcados.

  Uma reunião que se repete é gravada uma vez por data, todas com o mesmo
  `series_id`. `repeat_until` só existe no formulário.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Ufvision.Accounts.{Sector, User}
  alias Ufvision.{Clock, DateLimits, WebLink}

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
    field :series_id, Ecto.UUID
    field :repeats, Ecto.Enum, values: [:weekly, :biweekly, :monthly]

    field :repeat_until, :date, virtual: true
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
    |> WebLink.validate(:link)
    # o formulário manda um "" junto, para "nenhum marcado" também chegar aqui
    |> update_change(:sector_names, fn names -> Enum.reject(names || [], &(&1 in ["", nil])) end)
    |> validate_required([:title, :starts_at_local, :duration_minutes], message: "é obrigatório")
    |> validate_length(:title, min: 3, message: "use pelo menos 3 caracteres")
    |> validate_length(:title, max: 120, message: "use no máximo 120 caracteres")
    |> validate_length(:location, max: 200, message: "use no máximo 200 caracteres")
    |> validate_length(:agenda, max: 2000, message: "use no máximo 2000 caracteres")
    |> validate_length(:notes, max: 1000, message: "use no máximo 1000 caracteres")
    |> validate_number(:duration_minutes,
      greater_than_or_equal_to: 15,
      less_than_or_equal_to: 480,
      message: "deve ficar entre 15 minutos e 8 horas"
    )
    |> validate_sectors()
    |> validate_place()
    |> put_starts_at(now)
    |> DateLimits.validate_near(:starts_at_local, Clock.today(now))
  end

  @doc "A repetição, que só se escolhe ao marcar."
  def repeat_changeset(changeset, attrs, now \\ DateTime.utc_now()) do
    changeset = cast(changeset, attrs, [:repeats])

    if get_field(changeset, :repeats) do
      changeset
      |> cast(attrs, [:repeat_until])
      |> validate_required([:repeat_until], message: "é obrigatório")
      |> DateLimits.validate_near(:repeat_until, Clock.today(now))
      |> validate_repeats_once()
    else
      changeset
    end
  end

  defp validate_repeats_once(changeset) do
    if match?([_only_one], schedule(changeset)),
      do: add_error(changeset, :repeat_until, "é antes da segunda reunião"),
      else: changeset
  end

  @doc """
  Os horários de Brasília em que a reunião do changeset acontece, o primeiro
  incluído. Vazio enquanto as datas estiverem incompletas ou erradas.
  """
  def schedule(changeset) do
    first = get_field(changeset, :starts_at_local)
    repeats = get_field(changeset, :repeats)
    until = get_field(changeset, :repeat_until)

    errors? =
      Enum.any?([:starts_at_local, :repeat_until], &Keyword.has_key?(changeset.errors, &1))

    cond do
      errors? or is_nil(first) -> []
      is_nil(repeats) -> [first]
      is_nil(until) -> []
      true -> occurrences(first, repeats, until)
    end
  end

  defp occurrences(first, repeats, until) do
    [first]
    |> Stream.concat(Stream.map(Stream.iterate(1, &(&1 + 1)), &occurrence(first, repeats, &1)))
    |> Enum.take_while(&(not Date.after?(NaiveDateTime.to_date(&1), until)))
    |> then(&if &1 == [], do: [first], else: &1)
  end

  defp occurrence(first, :weekly, n), do: NaiveDateTime.add(first, 7 * n, :day)
  defp occurrence(first, :biweekly, n), do: NaiveDateTime.add(first, 14 * n, :day)

  # Mantém o dia da semana: quem marca na 2ª quarta do mês segue nas 2ªs quartas.
  # A 5ª, que nem todo mês tem, vira a última.
  defp occurrence(first, :monthly, n) do
    date = NaiveDateTime.to_date(first)
    month = date |> Date.beginning_of_month() |> Date.shift(month: n)
    to_weekday = Integer.mod(Date.day_of_week(date) - Date.day_of_week(month), 7)
    day = Date.add(month, to_weekday + 7 * (week_of_month(date) - 1))
    day = if day.month == month.month, do: day, else: Date.add(day, -7)

    NaiveDateTime.new!(day, NaiveDateTime.to_time(first))
  end

  @doc "Em qual das semanas do mês o dia cai: a 2ª quarta-feira do mês dá 2."
  def week_of_month(date), do: div(date.day - 1, 7) + 1

  @place_fields [:in_person, :online, :location, :link]

  @doc """
  O que o changeset muda, para repetir em `other`, outra reunião da mesma série. O
  horário vai deslocado do mesmo tanto de dias.
  """
  def changes_for(%Ecto.Changeset{} = changeset, %__MODULE__{} = other) do
    changes =
      Map.take(changeset.changes, [:title, :duration_minutes, :agenda, :notes, :sector_names])

    # O formato vai inteiro: só um dos campos poderia não combinar com os de `other`.
    changes =
      if Enum.any?(@place_fields, &is_map_key(changeset.changes, &1)),
        do: Map.merge(changes, Map.new(@place_fields, &{&1, get_field(changeset, &1)})),
        else: changes

    case fetch_change(changeset, :starts_at_local) do
      {:ok, new} ->
        days = Date.diff(new, changeset.data.starts_at_local)
        day = other.starts_at_local |> NaiveDateTime.to_date() |> Date.add(days)

        Map.put(
          changes,
          :starts_at_local,
          NaiveDateTime.new!(day, NaiveDateTime.to_time(new))
        )

      :error ->
        changes
    end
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

  defp trim(nil), do: nil
  defp trim(value), do: String.trim(value)
end

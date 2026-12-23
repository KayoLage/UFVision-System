defmodule Ufvision.Recruitment.Notice do
  @moduledoc """
  Edital de um processo seletivo. As datas são dias de Brasília, e o último dia
  de inscrição ainda conta como aberto.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Ufvision.{Clock, DateLimits, WebLink}

  schema "selection_notices" do
    field :title, :string
    field :description, :string
    field :opens_on, :date
    field :closes_on, :date
    field :notice_url, :string
    field :apply_url, :string

    timestamps(type: :utc_datetime)
  end

  def changeset(notice, attrs, today \\ Clock.today()) do
    notice
    |> cast(attrs, [:title, :description, :opens_on, :closes_on, :notice_url, :apply_url])
    |> update_change(:title, &(&1 && String.trim(&1)))
    |> WebLink.validate(:notice_url)
    |> WebLink.validate(:apply_url)
    |> validate_required([:title, :opens_on, :closes_on, :notice_url], message: "é obrigatório")
    |> validate_length(:title, min: 3, message: "use pelo menos 3 caracteres")
    |> validate_length(:title, max: 120, message: "use no máximo 120 caracteres")
    |> validate_length(:description, max: 2000, message: "use no máximo 2000 caracteres")
    |> DateLimits.validate_from_today(:opens_on, today)
    |> DateLimits.validate_from_today(:closes_on, today)
    |> validate_period()
  end

  defp validate_period(changeset) do
    opens_on = get_field(changeset, :opens_on)
    closes_on = get_field(changeset, :closes_on)

    # um erro por campo basta
    if opens_on && closes_on && !changeset.errors[:closes_on] &&
         Date.before?(closes_on, opens_on),
       do: add_error(changeset, :closes_on, "deve ser depois da abertura"),
       else: changeset
  end
end

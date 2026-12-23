defmodule Ufvision.DateLimits do
  @moduledoc """
  Limites das datas digitadas nos formulários. Só confere a data que mudou: o que
  foi salvo quando ela valia ainda pode ser corrigido depois.
  """
  import Ecto.Changeset

  @max_years 2

  @doc "Para o que ainda vai acontecer: hoje vale, ontem não."
  def validate_from_today(changeset, field, today) do
    changeset
    |> validate_change(field, fn ^field, date ->
      if Date.before?(date, today), do: [{field, "não pode ser antes de hoje"}], else: []
    end)
    |> validate_near(field, today)
  end

  @doc "Recusa o ano digitado errado (2205, 0026), para trás ou para a frente."
  def validate_near(changeset, field, today) do
    validate_change(changeset, field, fn ^field, value ->
      date = if is_struct(value, NaiveDateTime), do: NaiveDateTime.to_date(value), else: value

      near? =
        not Date.before?(date, Date.shift(today, year: -@max_years)) and
          not Date.after?(date, Date.shift(today, year: @max_years))

      # um erro por campo basta
      if near? or Keyword.has_key?(changeset.errors, field),
        do: [],
        else: [{field, "está a mais de #{@max_years} anos de hoje; confira o ano"}]
    end)
  end
end

defmodule Ufvision.Attendance.EntryForm do
  @moduledoc """
  Dados do formulário de correção/criação manual de um registro de ponto.

  Não é uma tabela: só valida o que foi digitado. `clock_in` e `clock_out` são
  horários de Brasília ("AAAA-MM-DDTHH:MM"); a
  conversão para UTC acontece em `Ufvision.Attendance`.

  Regras: a justificativa é obrigatória (10+ caracteres); entrada e saída não
  podem estar no futuro nem a mais de 2 anos; a saída vem depois da entrada; e a visita não pode
  passar de #{24}h (evita erro de digitação, como o dia errado).
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Ufvision.{Clock, DateLimits}

  @max_hours 24

  embedded_schema do
    field :clock_in, :naive_datetime
    field :clock_out, :naive_datetime
    field :reason, :string
  end

  def max_hours, do: @max_hours

  def changeset(form, attrs, now \\ DateTime.utc_now()) do
    form
    |> cast(attrs, [:clock_in, :clock_out, :reason])
    |> update_change(:reason, &String.trim/1)
    |> validate_required([:clock_in, :clock_out, :reason], message: "é obrigatório")
    |> validate_length(:reason, min: 10, message: "explique o motivo (pelo menos 10 caracteres)")
    |> validate_length(:reason, max: 1000, message: "use no máximo 1000 caracteres")
    |> validate_not_in_future(:clock_in, now)
    |> validate_not_in_future(:clock_out, now)
    |> DateLimits.validate_near(:clock_in, Clock.today(now))
    |> DateLimits.validate_near(:clock_out, Clock.today(now))
    |> validate_order()
  end

  defp validate_not_in_future(changeset, field, now) do
    local_now = Clock.to_local_naive(now)

    validate_change(changeset, field, fn _field, value ->
      if NaiveDateTime.compare(value, local_now) == :gt,
        do: [{field, "não pode estar no futuro"}],
        else: []
    end)
  end

  defp validate_order(changeset) do
    with %NaiveDateTime{} = clock_in <- get_field(changeset, :clock_in),
         %NaiveDateTime{} = clock_out <- get_field(changeset, :clock_out) do
      seconds = NaiveDateTime.diff(clock_out, clock_in)

      cond do
        seconds <= 0 ->
          add_error(changeset, :clock_out, "a saída deve ser depois da entrada")

        seconds > @max_hours * 3600 ->
          add_error(changeset, :clock_out, "a visita não pode passar de #{@max_hours}h")

        true ->
          changeset
      end
    else
      _ -> changeset
    end
  end
end

defmodule UfvisionWeb.Formatters do
  @moduledoc """
  Formatadores de exibição (equivalentes a `UFV.formatarDataHora`,
  `UFV.formatarData` e `UFV.formatarHoras` do front-end original).

  O banco guarda horários em UTC; aqui convertemos para o fuso de Brasília só
  na hora de mostrar. Requer a biblioteca `tz` configurada em `config/config.exs`.
  """

  @timezone "America/Sao_Paulo"

  def timezone, do: @timezone

  @doc "Converte um `DateTime` UTC para o horário de Brasília."
  def to_local(%DateTime{} = datetime), do: DateTime.shift_zone!(datetime, @timezone)

  @doc ~S|"03/12/2026 12:30"|
  def format_datetime(nil), do: ""

  def format_datetime(%DateTime{} = datetime) do
    datetime |> to_local() |> Calendar.strftime("%d/%m/%Y %H:%M")
  end

  @doc ~S|"03/12/2026"|
  def format_date(nil), do: ""
  def format_date(%Date{} = date), do: Calendar.strftime(date, "%d/%m/%Y")

  @doc ~S|Horas decimais -> "2h" ou "1h 30min".|
  def format_hours(hours) when is_number(hours) do
    total_minutes = round(hours * 60)
    h = div(total_minutes, 60)
    m = rem(total_minutes, 60)

    if m == 0 do
      "#{h}h"
    else
      "#{h}h #{String.pad_leading(Integer.to_string(m), 2, "0")}min"
    end
  end
end

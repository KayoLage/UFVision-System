defmodule UfvisionWeb.Formatters do
  @moduledoc """
  Formatadores de exibição (equivalentes a `UFV.formatarDataHora`,
  `UFV.formatarData` e `UFV.formatarHoras` do front-end original).

  O banco guarda horários em UTC; aqui convertemos para o fuso de Brasília só
  na hora de mostrar (a regra de fuso vive em `Ufvision.Clock`).
  """

  def timezone, do: Ufvision.Clock.timezone()

  @doc "Converte um `DateTime` UTC para o horário de Brasília."
  def to_local(%DateTime{} = datetime), do: Ufvision.Clock.to_local(datetime)

  @doc ~S|"03/12/2026 12:30"|
  def format_datetime(nil), do: ""

  def format_datetime(%DateTime{} = datetime) do
    datetime |> to_local() |> Calendar.strftime("%d/%m/%Y %H:%M")
  end

  @doc ~S|"03/12/2026"|
  def format_date(nil), do: ""
  def format_date(%Date{} = date), do: Calendar.strftime(date, "%d/%m/%Y")

  @months ~w(janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro
             dezembro)
  @weekdays ~w(segunda-feira terça-feira quarta-feira quinta-feira sexta-feira sábado domingo)

  @doc ~S|"dezembro"|
  def month_name(%Date{month: month}), do: Enum.at(@months, month - 1)

  @doc ~S|"quinta-feira"|
  def weekday_name(%Date{} = date), do: Enum.at(@weekdays, Date.day_of_week(date) - 1)

  @doc ~S|"dez"|
  def month_abbr(%Date{} = date), do: date |> month_name() |> String.slice(0, 3)

  @doc ~S|"qui"|
  def weekday_abbr(%Date{} = date), do: date |> weekday_name() |> String.slice(0, 3)

  @doc ~S|"qui, 03/12/2026 · 18:00–19:30"|
  def format_period(%DateTime{} = starts_at, minutes) do
    date = starts_at |> to_local() |> DateTime.to_date()

    "#{weekday_abbr(date)}, #{format_date(date)} · #{format_interval(starts_at, minutes)}"
  end

  @doc ~S|"18:00–19:30"|
  def format_interval(%DateTime{} = starts_at, minutes),
    do:
      "#{format_time(starts_at)}–#{starts_at |> DateTime.add(minutes, :minute) |> format_time()}"

  @doc ~S|"18:00"|
  def format_time(%DateTime{} = datetime),
    do: datetime |> to_local() |> Calendar.strftime("%H:%M")

  @doc ~S|Metros -> "180 m" ou "1,2 km".|
  def format_distance(meters) when meters < 1000, do: "#{meters} m"

  def format_distance(meters) do
    km = :erlang.float_to_binary(meters / 1000, decimals: 1)
    "#{String.replace(km, ".", ",")} km"
  end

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

defmodule Ufvision.Clock do
  @moduledoc """
  Regras de calendário no fuso de Brasília.

  O banco guarda tudo em UTC, mas "hoje", "esta semana" e "este mês" são
  conceitos do horário de Brasília. Por exemplo, 01:15 UTC de 04/12 ainda é
  22:15 de 03/12 em Brasília, e portanto ainda é "hoje" dia 03.

  As funções `beginning_of_*` devolvem o INSTANTE (em UTC) em que o período
  começou, prontos para comparar com `clock_in_at`.

  Requer a biblioteca `tz` configurada em `config/config.exs`.
  """

  @timezone "America/Sao_Paulo"

  def timezone, do: @timezone

  @doc "Converte um `DateTime` UTC para o horário de Brasília."
  def to_local(%DateTime{} = datetime), do: DateTime.shift_zone!(datetime, @timezone)

  @doc "Horário de Brasília (sem fuso, como `NaiveDateTime`) de um instante UTC."
  def to_local_naive(%DateTime{} = datetime) do
    datetime |> to_local() |> DateTime.to_naive()
  end

  @doc """
  Interpreta um `NaiveDateTime` digitado em horário de Brasília e devolve o
  instante em UTC (é o que vem de um `<input type="datetime-local">`).
  """
  def local_to_utc(%NaiveDateTime{} = naive) do
    case DateTime.from_naive(naive, @timezone) do
      {:ok, local} ->
        to_utc(local)

      {:ambiguous, first, _second} ->
        to_utc(first)

      {:gap, _just_before, just_after} ->
        to_utc(just_after)

      {:error, reason} ->
        raise ArgumentError, "horário inválido #{inspect(naive)}: #{inspect(reason)}"
    end
  end

  @doc "Data de hoje no horário de Brasília (`now` existe para testes)."
  def today(now \\ DateTime.utc_now()), do: local_date(now)

  @doc "00:00 (Brasília) do dia em que `datetime` cai, em UTC."
  def beginning_of_day(%DateTime{} = datetime) do
    datetime |> local_date() |> start_of_date()
  end

  @doc """
  00:00 (Brasília) do domingo da semana de `datetime`, em UTC.
  A semana começa no domingo, como no front-end original (`getDay()`).
  """
  def beginning_of_week(%DateTime{} = datetime) do
    date = local_date(datetime)
    # Date.day_of_week(date, :sunday): domingo = 1 ... sábado = 7
    days_since_sunday = Date.day_of_week(date, :sunday) - 1

    date |> Date.add(-days_since_sunday) |> start_of_date()
  end

  @doc "00:00 (Brasília) do dia 1º do mês de `datetime`, em UTC."
  def beginning_of_month(%DateTime{} = datetime) do
    datetime |> local_date() |> Date.beginning_of_month() |> start_of_date()
  end

  defp local_date(datetime), do: datetime |> to_local() |> DateTime.to_date()

  # Meia-noite local -> UTC. Os casos `ambiguous` e `gap` só existiriam em datas
  # antigas com horário de verão (extinto no Brasil em 2019), mas tratamos para
  # nunca estourar um erro.
  defp start_of_date(%Date{} = date) do
    case DateTime.new(date, ~T[00:00:00], @timezone) do
      {:ok, local} ->
        to_utc(local)

      {:ambiguous, first, _second} ->
        to_utc(first)

      {:gap, _just_before, just_after} ->
        to_utc(just_after)

      {:error, reason} ->
        raise ArgumentError, "data inválida #{inspect(date)}: #{inspect(reason)}"
    end
  end

  defp to_utc(%DateTime{} = datetime), do: DateTime.shift_zone!(datetime, "Etc/UTC")
end

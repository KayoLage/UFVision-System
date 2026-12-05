defmodule Ufvision.ClockTest do
  use ExUnit.Case, async: true

  alias Ufvision.Clock

  # 15:30 UTC = 12:30 em Brasília (UTC-3), quinta-feira, 03/12/2026
  @now ~U[2026-12-03 15:30:00Z]

  defp same_instant?(a, b), do: DateTime.compare(a, b) == :eq

  test "beginning_of_day/1: meia-noite de Brasília, expressa em UTC" do
    assert same_instant?(Clock.beginning_of_day(@now), ~U[2026-12-03 03:00:00Z])
  end

  test "beginning_of_day/1 usa o dia de Brasília, não o dia UTC" do
    # 01:15 UTC de 04/12 ainda é 22:15 de 03/12 em Brasília
    assert same_instant?(
             Clock.beginning_of_day(~U[2026-12-04 01:15:00Z]),
             ~U[2026-12-03 03:00:00Z]
           )
  end

  test "beginning_of_week/1: a semana começa no domingo" do
    assert same_instant?(Clock.beginning_of_week(@now), ~U[2026-11-29 03:00:00Z])
  end

  test "beginning_of_week/1 num domingo devolve o próprio dia" do
    # domingo 29/11, 09:00 em Brasília
    assert same_instant?(
             Clock.beginning_of_week(~U[2026-11-29 12:00:00Z]),
             ~U[2026-11-29 03:00:00Z]
           )
  end

  test "beginning_of_month/1" do
    assert same_instant?(Clock.beginning_of_month(@now), ~U[2026-12-01 03:00:00Z])
  end

  test "beginning_of_month/1 respeita o fuso na virada do mês" do
    # 02:00 UTC de 01/12 = 23:00 de 30/11 em Brasília -> ainda é novembro
    assert same_instant?(
             Clock.beginning_of_month(~U[2026-12-01 02:00:00Z]),
             ~U[2026-11-01 03:00:00Z]
           )
  end
end

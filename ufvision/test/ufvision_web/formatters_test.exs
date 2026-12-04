defmodule UfvisionWeb.FormattersTest do
  use ExUnit.Case, async: true

  alias UfvisionWeb.Formatters

  test "format_hours/1" do
    assert Formatters.format_hours(0) == "0h"
    assert Formatters.format_hours(2) == "2h"
    assert Formatters.format_hours(1.5) == "1h 30min"
    assert Formatters.format_hours(1.0833) == "1h 05min"
  end

  test "format_datetime/1 converte UTC para o horário de Brasília (UTC-3)" do
    assert Formatters.format_datetime(~U[2026-12-03 15:30:00Z]) == "03/12/2026 12:30"
  end

  test "format_datetime/1 respeita a virada de dia" do
    # 01:15 UTC de 04/12 ainda é 22:15 do dia 03/12 em Brasília
    assert Formatters.format_datetime(~U[2026-12-04 01:15:00Z]) == "03/12/2026 22:15"
  end

  test "format_date/1" do
    assert Formatters.format_date(~D[2026-03-09]) == "09/03/2026"
  end

  test "valores nulos viram texto vazio" do
    assert Formatters.format_datetime(nil) == ""
    assert Formatters.format_date(nil) == ""
  end
end

defmodule UfvisionWeb.DateTimeFieldTest do
  use ExUnit.Case, async: true

  import UfvisionWeb.DateTimeField, only: [join: 2, parse_dates: 2]

  test "junta data e hora, e não mexe no que não é do campo" do
    assert join(%{"x" => %{"data" => "2026-12-24", "hora" => "19:00"}}, ["x"]) ==
             %{"x" => "2026-12-24T19:00"}

    assert join(%{"x" => %{"data" => "", "hora" => ""}}, ["x"]) == %{"x" => ""}

    for params <- [%{}, %{"x" => "2026-12-24T19:00"}, %{"x" => %{"data" => ["a"], "hora" => "1"}}] do
      assert join(params, ["x"]) == params
    end
  end

  test "datas em dd/mm/aaaa viram ISO; o que não é data segue como veio" do
    assert parse_dates(%{"d" => "24/12/2026"}, ["d"]) == %{"d" => "2026-12-24"}

    assert join(%{"x" => %{"data" => "24/12/2026", "hora" => "19:00"}}, ["x"]) == %{
             "x" => "2026-12-24T19:00"
           }

    for value <- ["", "24/12", "2026-12-24", nil, ["a"]],
        do: assert(parse_dates(%{"d" => value}, ["d"]) == %{"d" => value})
  end
end

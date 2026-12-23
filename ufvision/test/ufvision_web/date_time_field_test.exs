defmodule UfvisionWeb.DateTimeFieldTest do
  use ExUnit.Case, async: true

  import UfvisionWeb.DateTimeField, only: [join: 2]

  test "junta data e hora, e não mexe no que não é do campo" do
    assert join(%{"x" => %{"data" => "2026-12-24", "hora" => "19:00"}}, ["x"]) ==
             %{"x" => "2026-12-24T19:00"}

    assert join(%{"x" => %{"data" => "", "hora" => ""}}, ["x"]) == %{"x" => ""}

    for params <- [%{}, %{"x" => "2026-12-24T19:00"}, %{"x" => %{"data" => ["a"], "hora" => "1"}}] do
      assert join(params, ["x"]) == params
    end
  end
end

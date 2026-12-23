defmodule Ufvision.HeadquartersTest do
  use ExUnit.Case, async: true

  alias Ufvision.Headquarters

  defp at(latitude, longitude, accuracy \\ 10),
    do: %{latitude: latitude, longitude: longitude, accuracy: accuracy}

  test "aceita a sede e os pontos a até 200 m" do
    assert Headquarters.check(at(-20.765253747523502, -42.86829557764488)) == {:ok, 0}
    assert Headquarters.check(at(-20.764417, -42.868343)) == {:ok, 93}
    assert {:ok, 188} = Headquarters.check(at(-20.763637073501002, -42.867782488116156, 0))
  end

  test "recusa longe, dizendo a distância" do
    # ~300 m ao norte
    assert {:error, {:too_far, 300}} = Headquarters.check(at(-20.762556, -42.868296))
  end

  test "o erro do GPS só desconta até 50 m" do
    # ~230 m ao norte
    point = &at(-20.763185, -42.868296, &1)
    assert {:error, {:too_far, _}} = Headquarters.check(point.(5))
    assert {:ok, _} = Headquarters.check(point.(40))
    # ~300 m: nem com precisão ruim
    assert {:error, {:too_far, _}} = Headquarters.check(at(-20.762556, -42.868296, 200))
  end

  test "com localização imprecisa, ainda reconhece quem está longe com certeza" do
    # ~2 km da sede: erro de 1 km não muda a resposta; erro de 5 km, sim
    assert {:error, {:too_far, _}} = Headquarters.check(at(-20.7546, -42.8825, 1000))
    assert {:error, :imprecise} = Headquarters.check(at(-20.7546, -42.8825, 5000))
  end

  test "recusa localização imprecisa, ausente ou adulterada" do
    assert {:error, :imprecise} = Headquarters.check(at(-20.7652, -42.8683, 201))

    for bad <- [nil, %{}, at("-20.7", "-42.8"), at(-200, 0), at(-20.7652, -42.8683, -1)] do
      assert {:error, :no_location} = Headquarters.check(bad)
    end
  end
end

defmodule Ufvision.RateLimiterTest do
  use ExUnit.Case, async: true

  alias Ufvision.RateLimiter

  # chave única por teste: a tabela é global e os testes rodam em paralelo
  defp key, do: {:test, System.unique_integer([:positive])}

  test "permite até o limite e bloqueia a partir daí, informando quanto falta" do
    k = key()

    assert :ok = RateLimiter.check(k, 3, 60_000)
    assert :ok = RateLimiter.check(k, 3, 60_000)
    assert :ok = RateLimiter.check(k, 3, 60_000)

    assert {:error, retry_ms} = RateLimiter.check(k, 3, 60_000)
    assert retry_ms > 0 and retry_ms <= 60_000
  end

  test "chaves diferentes não interferem entre si" do
    a = key()
    b = key()

    assert :ok = RateLimiter.check(a, 1, 60_000)
    assert {:error, _} = RateLimiter.check(a, 1, 60_000)
    assert :ok = RateLimiter.check(b, 1, 60_000)
  end

  test "reset/1 libera a chave" do
    k = key()
    assert :ok = RateLimiter.check(k, 1, 60_000)
    assert {:error, _} = RateLimiter.check(k, 1, 60_000)

    RateLimiter.reset(k)
    assert :ok = RateLimiter.check(k, 1, 60_000)
  end

  test "depois que a janela vence, volta a permitir" do
    k = key()
    assert :ok = RateLimiter.check(k, 1, 30)
    assert {:error, _} = RateLimiter.check(k, 1, 30)

    Process.sleep(50)
    assert :ok = RateLimiter.check(k, 1, 30)
  end
end

defmodule Ufvision.RateLimiter do
  @moduledoc """
  Limitador de tentativas simples, em memória (ETS), sem dependências externas.

  Janela fixa por chave: `check(key, limit, window_ms)` permite até `limit`
  chamadas por janela e, passando disso, devolve `{:error, ms_ate_liberar}`.

  Limitações assumidas (adequadas ao tamanho do projeto):

    * O estado vive na memória de UM nó: reiniciar o servidor zera as contagens
      e, com vários servidores, cada um conta separado.
    * Janela fixa permite uma rajada na virada da janela (até 2x o limite).
  """
  use GenServer

  @table __MODULE__
  @cleanup_every :timer.minutes(1)

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @doc "Conta uma tentativa para `key`. `:ok` ou `{:error, ms_ate_liberar}`."
  def check(key, limit, window_ms) do
    now = now_ms()

    # Um único update_counter atômico: incrementa a contagem e lê a validade.
    [count, expires_at] =
      :ets.update_counter(@table, key, [{2, 1}, {3, 0}], {key, 0, now + window_ms})

    cond do
      # janela antiga que ainda não foi limpa: recomeça a contagem
      expires_at <= now ->
        :ets.insert(@table, {key, 1, now + window_ms})
        :ok

      count <= limit ->
        :ok

      true ->
        {:error, expires_at - now}
    end
  end

  @doc "Zera a contagem de `key` (ex.: depois de um login bem-sucedido)."
  def reset(key) do
    :ets.delete(@table, key)
    :ok
  end

  @doc "Desconta uma tentativa de `key`: a que deu certo não conta contra quem divide a chave."
  def forgive(key) do
    :ets.update_counter(@table, key, {2, -1, 0, 0}, {key, 0, now_ms()})
    :ok
  end

  # ---------------------------------------------------------------- GenServer

  @impl true
  def init(:ok) do
    :ets.new(@table, [
      :named_table,
      :public,
      :set,
      read_concurrency: true,
      write_concurrency: true
    ])

    schedule_cleanup()
    {:ok, nil}
  end

  @impl true
  def handle_info(:cleanup, state) do
    # apaga as janelas já vencidas, para a tabela não crescer para sempre
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:<, :"$1", now_ms()}], [true]}])
    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, @cleanup_every)
  defp now_ms, do: System.monotonic_time(:millisecond)
end

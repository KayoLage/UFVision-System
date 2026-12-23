defmodule UfvisionWeb.SedeLive do
  @moduledoc """
  Tela da sede: só o QR Code do ponto, trocado a cada minuto. Não usa login; o
  link é assinado (ver `UfvisionWeb.CheckinQr`).
  """
  use UfvisionWeb, :live_view

  alias UfvisionWeb.CheckinQr

  @impl true
  def mount(%{"key" => key}, _session, socket) do
    if CheckinQr.valid_screen_key?(key) do
      if connected?(socket), do: :timer.send_interval(CheckinQr.rotate_every() * 1000, :rotate)
      {:ok, socket |> assign(page_title: "QR Code da sede", key: key) |> new_code()}
    else
      {:ok,
       socket
       |> put_flash(:error, "Este link da tela da sede não vale mais. Gere outro em Bater ponto.")
       |> redirect(to: ~p"/ponto")}
    end
  end

  # Confere a chave de novo: quem gerou o link pode ter deixado o cargo.
  @impl true
  def handle_info(:rotate, socket) do
    if CheckinQr.valid_screen_key?(socket.assigns.key),
      do: {:noreply, new_code(socket)},
      else: {:noreply, redirect(socket, to: ~p"/ponto")}
  end

  defp new_code(socket), do: assign(socket, :url, url(~p"/ponto/qr/#{CheckinQr.token()}"))

  @impl true
  def render(assigns) do
    ~H"""
    <main class="sede" id="sede" phx-hook="TelaAcesa">
      <Layouts.marca id="sede-marca" class="sede__marca" />
      <h1>Chegou na sede? Bata o ponto</h1>
      <div class="sede__qr" id="qr" data-url={@url} role="img" aria-label="QR Code para bater o ponto">
        {raw(CheckinQr.svg(@url))}
      </div>
      <p class="sede__sem-conexao" role="alert">
        Sem conexão: este QR Code pode não funcionar. Tentando reconectar…
      </p>
      <p class="texto-secundario">
        Aponte a câmera do celular e permita a localização. O código muda a cada minuto.
      </p>
    </main>
    """
  end
end

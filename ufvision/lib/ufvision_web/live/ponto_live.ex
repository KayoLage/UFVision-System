defmodule UfvisionWeb.PontoLive do
  @moduledoc """
  Bater ponto. A entrada exige ter lido o QR Code da sede há pouco
  (`UfvisionWeb.CheckinQr`) e estar no raio dela; a saída é sempre aceita, mas
  fica marcada quando não dá para confirmar o local (regras em `Attendance`).

  O usuário vem sempre da sessão, nunca de um evento: ninguém bate ponto por
  outra pessoa.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters
  import UfvisionWeb.Pagination, only: [pagination: 1, parse_page: 1]
  import UfvisionWeb.TeamComponents, only: [saida_nao_verificada: 1]

  alias Ufvision.{Accounts, Attendance}
  alias UfvisionWeb.CheckinQr

  @impl true
  def mount(_params, session, socket) do
    seconds_left = CheckinQr.scan_seconds_left(session)

    if connected?(socket) and seconds_left > 0,
      do: Process.send_after(self(), :scan_expired, seconds_left * 1000)

    user = socket.assigns.current_user

    {:ok,
     assign(socket,
       page_title: "Bater ponto",
       scanned: seconds_left > 0,
       screen_key: if(Accounts.can_show_qr?(user), do: CheckinQr.screen_key(user))
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, socket |> assign(:page, parse_page(params["pagina"])) |> load()}
  end

  @impl true
  def handle_event("clock_in", _params, %{assigns: %{scanned: false}} = socket) do
    {:noreply,
     put_flash(socket, :error, "Leia o QR Code da tela da sede para registrar a entrada.")}
  end

  def handle_event("clock_in", params, socket) do
    case Attendance.clock_in_on_site(socket.assigns.current_user, location(params)) do
      {:ok, _entry} ->
        {:noreply, socket |> put_flash(:info, "Entrada registrada.") |> load()}

      {:error, reason} ->
        {:noreply, socket |> put_flash(:error, error_message(reason, params)) |> load()}
    end
  end

  def handle_event("clock_out", params, socket) do
    case Attendance.clock_out_with_location(socket.assigns.current_user, location(params)) do
      {:ok, %{clock_out_verified: true}} ->
        {:noreply, socket |> put_flash(:info, "Saída registrada.") |> load()}

      {:ok, _entry} ->
        message = "Saída registrada, mas sem confirmar que você estava na sede."
        {:noreply, socket |> put_flash(:info, message) |> load()}

      {:error, reason} ->
        {:noreply, socket |> put_flash(:error, error_message(reason, params)) |> load()}
    end
  end

  @impl true
  def handle_info(:scan_expired, socket), do: {:noreply, assign(socket, :scanned, false)}

  # ---------------------------------------------------------------- Auxiliares

  defp load(socket) do
    user = socket.assigns.current_user
    now = DateTime.utc_now()

    assign(socket,
      open_entry: Attendance.get_open_entry(user, now),
      history: Attendance.paginate_entries(user, socket.assigns.page),
      summary: Attendance.summary(user, now),
      now: now
    )
  end

  # Sem as três medidas (permissão negada, GPS desligado), não há localização.
  defp location(%{"latitude" => latitude, "longitude" => longitude, "accuracy" => accuracy}),
    do: %{latitude: latitude, longitude: longitude, accuracy: accuracy}

  defp location(_params), do: nil

  defp error_message(:already_clocked_in, _), do: "Você já tem uma entrada em aberto."
  defp error_message(:not_clocked_in, _), do: "Você não tem uma entrada em aberto."

  defp error_message({:too_far, meters}, _),
    do: "Você está a #{format_distance(meters)} da sede. Registre a entrada quando chegar."

  defp error_message(:imprecise, _),
    do: "A localização veio imprecisa. Ligue o GPS (localização precisa) e tente de novo."

  defp error_message(:no_location, %{"error" => "denied"}),
    do:
      "A localização está bloqueada. Libere-a para este site nas configurações do navegador e tente de novo."

  defp error_message(:no_location, _),
    do:
      "Não foi possível obter sua localização. Ligue o GPS e tente de novo; se não der, peça o registro à chefia."

  defp error_message(_changeset, _), do: "Não foi possível registrar. Tente de novo."
end

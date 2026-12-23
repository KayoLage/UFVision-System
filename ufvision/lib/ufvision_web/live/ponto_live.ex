defmodule UfvisionWeb.PontoLive do
  @moduledoc """
  Bater ponto. A entrada exige estar no raio da sede, segundo a localização do
  navegador; a saída é sempre aceita, mas fica marcada quando não dá para
  confirmar o local (regras em `Attendance`).

  O usuário vem sempre da sessão, nunca de um evento: ninguém bate ponto por
  outra pessoa.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters
  import UfvisionWeb.Pagination, only: [pagination: 1, parse_page: 1]
  import UfvisionWeb.TeamComponents, only: [saida_nao_verificada: 1]

  alias Ufvision.Attendance

  @impl true
  def mount(_params, _session, %{assigns: %{current_user: %{role: :advisor} = user}} = socket),
    do: {:ok, redirect(socket, to: UfvisionWeb.Auth.home_path(user))}

  def mount(_params, _session, socket), do: {:ok, assign(socket, page_title: "Bater ponto")}

  @impl true
  def handle_params(params, _uri, socket) do
    # O histórico começa recolhido; quem veio de um link da paginação já o quer aberto.
    {:noreply,
     socket
     |> assign(page: parse_page(params["pagina"]), history_open: is_map_key(params, "pagina"))
     |> load()}
  end

  @impl true
  def handle_event("toggle_history", _params, socket),
    do: {:noreply, update(socket, :history_open, &(!&1))}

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

  # Evento forjado: não há o que fazer.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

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

  defp count_label(0), do: "nenhum ainda"
  defp count_label(1), do: "1 registro"
  defp count_label(total), do: "#{total} registros"

  # Sem as três medidas (permissão negada, GPS desligado), não há localização.
  defp location(%{"latitude" => latitude, "longitude" => longitude, "accuracy" => accuracy}),
    do: %{latitude: latitude, longitude: longitude, accuracy: accuracy}

  defp location(_params), do: nil

  defp error_message(:already_clocked_in, _), do: "Você já tem uma entrada em aberto."
  defp error_message(:not_clocked_in, _), do: "Você não tem uma entrada em aberto."

  defp error_message({:too_far, meters}, _),
    do: "Você não está dentro do raio da sede (distância: #{format_distance(meters)})."

  defp error_message(:imprecise, _),
    do: "Localização imprecisa. Tente novamente."

  defp error_message(:no_location, %{"error" => "denied"}),
    do:
      "A localização está bloqueada. Libere-a para este site nas configurações do navegador e tente de novo."

  defp error_message(:no_location, _),
    do:
      "Não foi possível obter sua localização. Ligue o GPS e tente de novo; se não der, peça o registro à chefia."

  defp error_message(_changeset, _), do: "Não foi possível registrar. Tente de novo."
end

defmodule Ufvision.Headquarters do
  @moduledoc """
  Confere se uma localização está na sede (coordenadas e raio em
  `config :ufvision, Ufvision.Headquarters`).

  A posição vem do navegador da pessoa e pode ser falsificada: esta checagem
  dificulta bater ponto de longe, mas não é uma prova de presença.
  """

  @earth_radius_m 6_371_000
  # O erro do GPS conta a favor da pessoa, até este limite.
  @max_tolerance_m 50
  # Pior que isto não é GPS (ex.: localização pela internet, ou "aproximada").
  @max_accuracy_m 200

  @type location :: %{latitude: number, longitude: number, accuracy: number} | nil

  @doc """
  `{:ok, metros}` se `location` está na sede. Senão, `{:error, motivo}`:
  `{:too_far, metros}`, `:imprecise` ou `:no_location`.
  """
  def check(%{latitude: lat, longitude: lon, accuracy: accuracy})
      when is_number(lat) and lat >= -90 and lat <= 90 and
             is_number(lon) and lon >= -180 and lon <= 180 and
             is_number(accuracy) and accuracy >= 0 do
    distance = distance_m({lat, lon}, {config(:latitude), config(:longitude)})

    cond do
      # longe mesmo descontando todo o erro: a imprecisão não muda a resposta
      distance - accuracy > config(:radius_m) -> {:error, {:too_far, round(distance)}}
      accuracy > @max_accuracy_m -> {:error, :imprecise}
      distance - min(accuracy, @max_tolerance_m) <= config(:radius_m) -> {:ok, round(distance)}
      true -> {:error, {:too_far, round(distance)}}
    end
  end

  def check(_location), do: {:error, :no_location}

  @doc "Endereço que abre a sede no Google Maps."
  def maps_url do
    query = URI.encode_query(api: 1, query: "#{config(:latitude)},#{config(:longitude)}")
    "https://www.google.com/maps/search/?" <> query
  end

  @doc "Distância em metros entre dois pontos `{latitude, longitude}` (haversine)."
  def distance_m({lat1, lon1}, {lat2, lon2}) do
    [lat1, lon1, lat2, lon2] = Enum.map([lat1, lon1, lat2, lon2], &(&1 * :math.pi() / 180))

    a =
      :math.pow(:math.sin((lat2 - lat1) / 2), 2) +
        :math.cos(lat1) * :math.cos(lat2) * :math.pow(:math.sin((lon2 - lon1) / 2), 2)

    2 * @earth_radius_m * :math.asin(min(:math.sqrt(a), 1.0))
  end

  defp config(key), do: Application.fetch_env!(:ufvision, __MODULE__) |> Keyword.fetch!(key)
end

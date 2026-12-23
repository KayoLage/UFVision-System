defmodule UfvisionWeb.DateTimeField do
  @moduledoc """
  Campo de data e hora com o horário sempre em 24 h.

  O `<input type="datetime-local">` segue o idioma do navegador e mostra AM/PM
  em quem o usa em inglês. Aqui a data e a hora são dois campos (`[data]` e
  `[hora]`), que `join/2` junta de novo em "AAAA-MM-DDTHH:MM" para os contextos.
  """
  use Phoenix.Component

  attr :field, Phoenix.HTML.FormField, required: true
  attr :data, :string, default: "Data", doc: "rótulo da data"
  attr :hora, :string, default: "Horário", doc: "rótulo da hora"
  attr :max, :string, default: nil, doc: "maior data aceita (AAAA-MM-DD)"

  def data_hora(assigns) do
    {date, time} = split(assigns.field.value)
    assigns = assign(assigns, date: date, time: time)

    ~H"""
    <div class="campo">
      <label for={"#{@field.id}_data"}>{@data}</label>
      <input
        type="date"
        id={"#{@field.id}_data"}
        name={"#{@field.name}[data]"}
        value={@date}
        max={@max}
        required
      />
    </div>
    <div class="campo">
      <label for={"#{@field.id}_hora"}>{@hora}</label>
      <input
        type="text"
        inputmode="numeric"
        autocomplete="off"
        id={"#{@field.id}_hora"}
        name={"#{@field.name}[hora]"}
        value={@time}
        placeholder="19:00"
        maxlength="5"
        pattern="([01][0-9]|2[0-3]):[0-5][0-9]"
        title="Horário de 00:00 a 23:59"
        data-hora
        required
      />
    </div>
    """
  end

  @doc "Junta a data e a hora de cada campo de `keys` nos parâmetros do formulário."
  def join(params, keys) do
    Enum.reduce(keys, params, fn key, params ->
      case params do
        %{^key => %{"data" => "", "hora" => ""}} ->
          Map.put(params, key, "")

        %{^key => %{"data" => date, "hora" => time}} when is_binary(date) and is_binary(time) ->
          Map.put(params, key, "#{date}T#{time}")

        _ ->
          params
      end
    end)
  end

  defp split(%NaiveDateTime{} = value), do: value |> NaiveDateTime.to_iso8601() |> split()

  defp split(value) when is_binary(value) do
    case String.split(value, "T", parts: 2) do
      [date, time] -> {date, String.slice(time, 0, 5)}
      _ -> {"", ""}
    end
  end

  defp split(_value), do: {"", ""}
end

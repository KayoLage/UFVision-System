defmodule UfvisionWeb.DateTimeField do
  @moduledoc """
  Campos de data (dd/mm/aaaa) e de data e hora (24 h).

  Os campos nativos seguem o idioma do navegador: em inglês, mostram mm/dd/aaaa e
  AM/PM. Aqui são campos de texto, com máscara em `assets/js/ufvision.js`, e quem
  recebe o formulário converte de volta para o formato ISO dos contextos: datas
  com `parse_dates/2`; data e hora (`[data]` e `[hora]`), com `join/2`.
  """
  use Phoenix.Component

  @doc "Campo de data, sem o rótulo. O botão abre o calendário do navegador."
  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :value, :any, required: true
  attr :min, :string, default: nil, doc: "menor data do calendário (AAAA-MM-DD)"
  attr :max, :string, default: nil, doc: "maior data do calendário (AAAA-MM-DD)"
  attr :required, :boolean, default: false

  def data(assigns) do
    ~H"""
    <div class="campo-data">
      <input
        type="text"
        inputmode="numeric"
        autocomplete="off"
        id={@id}
        name={@name}
        value={to_br(@value)}
        placeholder="dd/mm/aaaa"
        maxlength="10"
        pattern="(0[1-9]|[12][0-9]|3[01])/(0[1-9]|1[0-2])/[0-9]{4}"
        title="Data no formato dd/mm/aaaa"
        data-data
        required={@required}
      />
      <button type="button" class="campo-data__botao" aria-label="Abrir calendário" data-calendario>
        <svg
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2"
          stroke-linecap="round"
          aria-hidden="true"
        >
          <rect x="3.5" y="5" width="17" height="15.5" rx="2" />
          <path d="M3.5 10h17M8 2.5V6M16 2.5V6" />
        </svg>
      </button>
      <%!-- Só empresta o calendário: sem nome, não vai no formulário. --%>
      <input type="date" min={@min} max={@max} tabindex="-1" aria-hidden="true" />
    </div>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :data, :string, default: "Data", doc: "rótulo da data"
  attr :hora, :string, default: "Horário", doc: "rótulo da hora"
  attr :min, :string, default: nil, doc: "menor data do calendário (AAAA-MM-DD)"
  attr :max, :string, default: nil, doc: "maior data do calendário (AAAA-MM-DD)"

  def data_hora(assigns) do
    {date, time} = split(assigns.field.value)
    assigns = assign(assigns, date: date, time: time)

    ~H"""
    <div class="campo">
      <label for={"#{@field.id}_data"}>{@data}</label>
      <.data
        id={"#{@field.id}_data"}
        name={"#{@field.name}[data]"}
        value={@date}
        min={@min}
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
          Map.put(params, key, "#{to_iso(date)}T#{time}")

        _ ->
          params
      end
    end)
  end

  @doc "Converte as datas dd/mm/aaaa de `keys` para AAAA-MM-DD. O resto passa como veio."
  def parse_dates(params, keys) do
    Enum.reduce(keys, params, fn key, params ->
      case params do
        %{^key => date} when is_binary(date) -> Map.put(params, key, to_iso(date))
        _ -> params
      end
    end)
  end

  # Trocam só a ordem: uma data que não existe (31/02) segue adiante, para o
  # changeset recusar e o campo continuar mostrando o que foi digitado.
  defp to_iso(date),
    do: String.replace(date, ~r"\A\s*(\d{2})/(\d{2})/(\d{4})\s*\z", "\\3-\\2-\\1")

  defp to_br(nil), do: ""

  defp to_br(date),
    do: date |> to_string() |> String.replace(~r"\A(\d{4})-(\d{2})-(\d{2})\z", "\\3/\\2/\\1")

  defp split(%NaiveDateTime{} = value), do: value |> NaiveDateTime.to_iso8601() |> split()

  defp split(value) when is_binary(value) do
    case String.split(value, "T", parts: 2) do
      [date, time] -> {date, String.slice(time, 0, 5)}
      _ -> {"", ""}
    end
  end

  defp split(_value), do: {"", ""}
end

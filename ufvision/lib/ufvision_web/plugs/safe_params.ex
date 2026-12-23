defmodule UfvisionWeb.Plugs.SafeParams do
  @moduledoc """
  Recusa (400) parâmetros que nenhum formulário do site envia: byte nulo, que o
  PostgreSQL não aceita, e lista ou mapa onde deveria haver texto. Sem isto, um
  pedido forjado viraria erro 500. As telas LiveView conferem os eventos com a
  mesma `safe?/1` (ver `UfvisionWeb.Auth`).
  """

  # Campos de data e hora, enviados como `campo[data]` e `campo[hora]`.
  @date_times ~w(clock_in clock_out starts_at_local)

  def init(opts), do: opts

  def call(conn, _opts) do
    if safe?(conn.params), do: conn, else: raise(Plug.BadRequestError)
  end

  @doc "`params` tem só o que os formulários enviam: `campo`, `form[campo]` e `form[campo][]`."
  def safe?(params), do: Enum.all?(params, fn {_name, value} -> form?(value) or field?(value) end)

  defp form?(%{} = form) when not is_struct(form) do
    Enum.all?(form, fn {name, value} ->
      field?(value) or (name in @date_times and date_time?(value))
    end)
  end

  defp form?(_value), do: false

  defp date_time?(%{} = parts), do: Enum.all?(parts, fn {_part, value} -> text?(value) end)
  defp date_time?(_value), do: false

  defp field?(%Plug.Upload{}), do: true
  defp field?(values) when is_list(values), do: Enum.all?(values, &text?/1)
  defp field?(value), do: text?(value)

  # Os eventos do LiveView também trazem números, booleanos e nulos.
  defp text?(value) when is_binary(value), do: not String.contains?(value, <<0>>)
  defp text?(value), do: is_number(value) or is_atom(value)
end

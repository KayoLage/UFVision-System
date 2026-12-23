defmodule UfvisionWeb.FaltasHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.DateTimeField, only: [data: 1]

  import UfvisionWeb.Formatters
  import UfvisionWeb.TeamComponents, only: [pessoa: 1]

  embed_templates "faltas_html/*"

  @doc "Lista de mensagens de erro do changeset, ex.: [\"Motivo: escreva pelo menos 10 caracteres\"]."
  def error_messages(%Ecto.Changeset{} = changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(&format_error/1)
    |> Enum.flat_map(fn {field, messages} ->
      Enum.map(messages, &"#{field_label(field)}: #{&1}")
    end)
  end

  defp field_label(:meeting_date), do: "Data da reunião"
  defp field_label(:meeting_id), do: "Reunião"
  defp field_label(:reason), do: "Motivo"
  defp field_label(other), do: to_string(other)

  # Erro de conversão (ex.: data adulterada) vem em inglês do Ecto.
  defp format_error({"is invalid", _opts}), do: "valor inválido"

  defp format_error({message, opts}) do
    Regex.replace(~r"%{(\w+)}", message, fn _, key ->
      opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
    end)
  end
end

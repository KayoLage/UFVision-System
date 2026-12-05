defmodule UfvisionWeb.FormErrors do
  @moduledoc """
  Transforma os erros de um changeset em frases para exibir ao usuário.

  `labels` mapeia campo -> rótulo, ex.: `%{email: "E-mail"}`.
  """

  def messages(%Ecto.Changeset{} = changeset, labels \\ %{}) do
    changeset
    |> Ecto.Changeset.traverse_errors(&format_error/1)
    |> Enum.flat_map(fn {field, messages} ->
      label = Map.get(labels, field, to_string(field))
      Enum.map(messages, &"#{label}: #{&1}")
    end)
  end

  # Erro de conversão (ex.: valor adulterado) vem em inglês do Ecto.
  defp format_error({"is invalid", _opts}), do: "valor inválido"

  defp format_error({message, opts}) do
    Regex.replace(~r"%{(\w+)}", message, fn _, key ->
      opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
    end)
  end
end

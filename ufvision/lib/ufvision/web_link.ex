defmodule Ufvision.WebLink do
  @moduledoc "Campo de changeset com um link clicável: só http(s)."
  import Ecto.Changeset

  def validate(changeset, field) do
    changeset
    |> update_change(field, &normalize/1)
    |> validate_length(field, max: 500, message: "use no máximo 500 caracteres")
    |> validate_format(field, ~r/\Ahttps?:\/\/\S+\z/, message: "deve começar com https://")
  end

  # "meet.google.com/abc" também serve: ganha o https:// que falta.
  defp normalize(nil), do: nil

  defp normalize(link) do
    link = String.trim(link)
    if link =~ ~r/\A[\w-]+(\.[\w-]+)+(\/\S*)?\z/, do: "https://" <> link, else: link
  end
end

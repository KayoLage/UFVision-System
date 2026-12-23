defmodule Ufvision.Accounts.Photo do
  @moduledoc """
  Foto de um membro. O navegador já a envia recortada e pequena (`iniciarFoto`); aqui
  só se confere, pelo conteúdo e não pelo nome do arquivo, que é mesmo uma imagem.
  """
  use Ecto.Schema

  @max_bytes 500_000

  @primary_key false
  schema "user_photos" do
    field :user_id, :id, primary_key: true
    field :content, :binary, redact: true
    field :content_type, :string
  end

  @doc "`{:ok, foto, versão}` ou `{:error, mensagem}`. A versão muda junto com a imagem."
  def build(user_id, content) do
    type = content_type(content)

    cond do
      is_nil(type) ->
        {:error, "use uma imagem JPG, PNG ou WebP"}

      byte_size(content) > @max_bytes ->
        {:error, "é pesada demais (o máximo é #{div(@max_bytes, 1000)} KB)"}

      true ->
        version =
          :sha256
          |> :crypto.hash(content)
          |> Base.encode16(case: :lower)
          |> binary_part(0, 16)

        {:ok, %__MODULE__{user_id: user_id, content: content, content_type: type}, version}
    end
  end

  defp content_type(<<0xFF, 0xD8, 0xFF, _::binary>>), do: "image/jpeg"
  defp content_type(<<0x89, "PNG\r\n", 0x1A, "\n", _::binary>>), do: "image/png"
  defp content_type(<<"RIFF", _::binary-size(4), "WEBP", _::binary>>), do: "image/webp"
  defp content_type(_other), do: nil
end

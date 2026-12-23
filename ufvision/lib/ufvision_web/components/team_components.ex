defmodule UfvisionWeb.TeamComponents do
  @moduledoc "Componentes visuais da área da equipe (estilos em priv/static/css/quadro.css)."
  use Phoenix.Component

  @doc "Etiqueta com o nome e a cor do setor."
  attr :sector, Ufvision.Accounts.Sector, required: true

  def setor_tag(assigns) do
    ~H"""
    <span class="setor-tag" style={"--cor-setor: #{@sector.color}"}>{@sector.name}</span>
    """
  end

  @doc "Círculo com as iniciais da pessoa, na cor do setor."
  attr :name, :string, required: true
  attr :sector, Ufvision.Accounts.Sector, required: true

  def avatar(assigns) do
    ~H"""
    <span class="avatar" style={"--cor-setor: #{@sector.color}"} title={@name}>
      <span aria-hidden="true">{initials(@name)}</span>
      <span class="sr-only">{@name}</span>
    </span>
    """
  end

  @doc ~S|"Kayo Lage" -> "KL"; "Ana" -> "A".|
  def initials(name) do
    words = String.split(name)

    [List.first(words), if(length(words) > 1, do: List.last(words))]
    |> Enum.map_join(&String.first(&1 || ""))
    |> String.upcase()
  end
end

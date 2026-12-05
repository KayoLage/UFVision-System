defmodule UfvisionWeb.Pagination do
  @moduledoc """
  Paginação simples por link (`?pagina=N`): funciona sem JavaScript.
  """
  use Phoenix.Component

  @doc "Número da página vindo da URL; qualquer coisa inválida vira 1."
  def parse_page(raw) when is_binary(raw) do
    case Integer.parse(raw) do
      {page, ""} when page > 0 -> page
      _ -> 1
    end
  end

  def parse_page(_raw), do: 1

  attr :page, :integer, required: true
  attr :total_pages, :integer, required: true
  attr :path, :string, required: true, doc: "caminho base, ex.: /ponto"

  def pagination(assigns) do
    ~H"""
    <nav :if={@total_pages > 1} class="paginacao" aria-label="Paginação">
      <a :if={@page > 1} href={page_href(@path, @page - 1)}>← Mais recentes</a>
      <span class="texto-secundario">Página {@page} de {@total_pages}</span>
      <a :if={@page < @total_pages} href={page_href(@path, @page + 1)}>Mais antigos →</a>
    </nav>
    """
  end

  defp page_href(path, 1), do: path
  defp page_href(path, page), do: "#{path}?pagina=#{page}"
end

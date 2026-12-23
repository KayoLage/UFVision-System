defmodule UfvisionWeb.PageController do
  @moduledoc "Páginas públicas: início, sobre e apoie."
  use UfvisionWeb, :controller

  alias Ufvision.Contact

  def home(conn, _params) do
    render(conn, :home, page_title: "Início", changeset: Contact.change_message())
  end

  def about(conn, _params) do
    render(conn, :about, page_title: "Sobre")
  end

  def support(conn, _params) do
    render(conn, :support, page_title: "Apoie")
  end
end

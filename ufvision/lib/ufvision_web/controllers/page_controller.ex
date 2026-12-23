defmodule UfvisionWeb.PageController do
  @moduledoc "Páginas públicas: início, sobre, processo seletivo e apoie."
  use UfvisionWeb, :controller

  alias Ufvision.{Contact, Recruitment}

  def home(conn, _params) do
    render(conn, :home,
      page_title: "Início",
      changeset: Contact.change_message(),
      open_notice: Recruitment.open_notice()
    )
  end

  def about(conn, _params) do
    render(conn, :about, page_title: "Sobre")
  end

  def support(conn, _params) do
    render(conn, :support, page_title: "Apoie")
  end

  def selection(conn, _params) do
    {past, current} =
      Enum.split_with(Recruitment.list_notices(), &(Recruitment.status(&1) == :closed))

    render(conn, :selection, page_title: "Processo Seletivo", current: current, past: past)
  end
end

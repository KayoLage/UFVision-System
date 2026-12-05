defmodule UfvisionWeb.PageHTML do
  @moduledoc "Páginas renderizadas pelo PageController (templates em page_html/)."
  use UfvisionWeb, :html

  embed_templates "page_html/*"

  @contact_labels %{name: "Nome", email: "E-mail", message: "Mensagem"}

  def contact_errors(%Ecto.Changeset{} = changeset) do
    UfvisionWeb.FormErrors.messages(changeset, @contact_labels)
  end
end

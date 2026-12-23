defmodule UfvisionWeb.ContaHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.TeamComponents, only: [initials: 1, photo_path: 1]

  alias Ufvision.Accounts

  embed_templates "conta_html/*"
end

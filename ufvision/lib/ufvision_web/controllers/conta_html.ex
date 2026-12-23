defmodule UfvisionWeb.ContaHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.SenhaHTML, only: [campos_nova_senha: 1]
  import UfvisionWeb.TeamComponents, only: [initials: 1, photo_path: 1]

  alias Ufvision.Accounts

  embed_templates "conta_html/*"
end

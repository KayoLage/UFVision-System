defmodule UfvisionWeb.UsuariosHTML do
  use UfvisionWeb, :html

  alias Ufvision.Accounts

  embed_templates "usuarios_html/*"

  @labels %{name: "Nome", email: "E-mail", role: "Cargo", sector: "Setor"}

  @doc "Cargos da Capitania: o capitão geral e o de cada setor, como {setor, rótulo}."
  def captaincies(sectors) do
    general = Accounts.captaincy()

    [
      {general, "Capitão Geral"}
      | for(%{name: name} <- sectors, name != general, do: {name, "Capitão #{name}"})
    ]
  end

  @doc "Escolha do setor e, na Capitania, do cargo (o formulário leva a classe form-setor)."
  attr :sectors, :list, required: true
  attr :params, :map, required: true

  def campos_setor(assigns) do
    ~H"""
    <div class="campo">
      <label for="usuario_sector">Setor</label>
      <select id="usuario_sector" name="usuario[sector]" required>
        <option value="">Escolha o setor</option>
        <option
          :for={sector <- @sectors}
          value={sector.name}
          selected={@params["sector"] == sector.name}
        >
          {sector.name}
        </option>
      </select>
    </div>
    <%!-- Só aparece com a Capitania escolhida (pages.css). --%>
    <div class="campo campo--capitania">
      <label for="usuario_captaincy">Cargo na Capitania</label>
      <select id="usuario_captaincy" name="usuario[captaincy]">
        <option value="">Escolha o cargo</option>
        <option
          :for={{sector, label} <- captaincies(@sectors)}
          value={sector}
          selected={@params["captaincy"] == sector}
        >
          {label}
        </option>
      </select>
      <p class="texto-secundario" style="margin: 6px 0 0;">
        O Capitão Geral tem acesso a tudo. O de um setor cuida só dos membros e das tarefas dele.
      </p>
    </div>
    """
  end

  def error_messages(%Ecto.Changeset{} = changeset),
    do: UfvisionWeb.FormErrors.messages(changeset, @labels)
end

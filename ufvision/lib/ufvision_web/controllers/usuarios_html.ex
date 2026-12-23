defmodule UfvisionWeb.UsuariosHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.Formatters, only: [format_datetime: 1]
  import UfvisionWeb.TeamComponents, only: [pessoa: 1]

  alias Ufvision.Accounts

  embed_templates "usuarios_html/*"

  @labels %{
    name: "Nome completo",
    email: "E-mail",
    registration_number: "Matrícula",
    role: "Cargo",
    sector: "Setor",
    outgoing_sector: "Seu novo setor"
  }

  @doc "Escolha do setor e, na Capitania, do cargo (o formulário leva a classe form-setor)."
  attr :sectors, :list, required: true
  attr :captaincies, :list, required: true
  attr :params, :map, required: true
  attr :target, :any, default: nil, doc: "quem vai trocar de cargo; nil no cadastro"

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
        <option value={Accounts.advisor()} selected={@params["sector"] == Accounts.advisor()}>
          Orientador (sem setor)
        </option>
      </select>
      <p class="texto-secundario campo__orientador" style="margin: 6px 0 0;">
        O orientador acompanha tudo (tarefas, reuniões, horas, faltas e desempenho), mas não altera
        nada, não bate ponto e não entra na média da equipe.
      </p>
    </div>
    <%!-- Só aparece com a Capitania escolhida (pages.css). --%>
    <div class="campo campo--capitania campo--obrigatorio">
      <label for="usuario_captaincy">Cargo na Capitania</label>
      <select id="usuario_captaincy" name="usuario[captaincy]">
        <option value="">Escolha o cargo</option>
        <option
          :for={position <- @captaincies}
          value={position.sector}
          selected={@params["captaincy"] == position.sector}
          disabled={is_nil(@target) && position.holder != nil}
        >
          {position.label}{holder_note(position.holder, @target)}
        </option>
      </select>
      <p class="texto-secundario" style="margin: 6px 0 0;">
        <%= if @target do %>
          Cada cargo é de uma pessoa só: quem estiver nele hoje vira membro do setor.
        <% else %>
          Cada cargo é de uma pessoa só. Para substituir alguém, crie a pessoa como membro de um setor
          e depois use “Alterar cargo” na lista de Membros.
        <% end %>
      </p>
    </div>
    """
  end

  defp holder_note(nil, _target), do: ""
  defp holder_note(%{id: id}, %{id: id}), do: " (cargo atual)"
  defp holder_note(holder, _target), do: " (hoje: #{holder.name})"

  def error_messages(%Ecto.Changeset{} = changeset),
    do: UfvisionWeb.FormErrors.messages(changeset, @labels)
end

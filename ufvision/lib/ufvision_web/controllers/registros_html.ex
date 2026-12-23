defmodule UfvisionWeb.RegistrosHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.DateTimeField, only: [data_hora: 1]
  import UfvisionWeb.Formatters
  import UfvisionWeb.Pagination, only: [pagination: 1]
  import UfvisionWeb.TeamComponents, only: [saida_nao_verificada: 1]
  alias Ufvision.Accounts
  alias Ufvision.Attendance
  alias Ufvision.Clock

  embed_templates "registros_html/*"

  @labels %{clock_in: "Entrada", clock_out: "Saída", reason: "Justificativa"}

  def error_messages(%Ecto.Changeset{} = changeset),
    do: UfvisionWeb.FormErrors.messages(changeset, @labels)

  def action_label(:edited), do: "Correção"
  def action_label(:created), do: "Registro manual"

  # Formulário compartilhado entre "novo" e "corrigir".
  attr :changeset, Ecto.Changeset, required: true
  attr :action, :string, required: true
  attr :method, :string, default: "post"
  attr :submit, :string, required: true
  attr :cancel, :string, required: true

  def entry_form(assigns) do
    ~H"""
    <.form
      :let={f}
      for={to_form(@changeset, as: :registro)}
      action={@action}
      method={@method}
      id="form-registro"
    >
      <div class="modal__dupla">
        <.data_hora
          field={f[:clock_in]}
          data="Data da entrada"
          hora="Horário da entrada"
          max={Date.to_iso8601(Clock.today())}
        />
        <.data_hora
          field={f[:clock_out]}
          data="Data da saída"
          hora="Horário da saída"
          max={Date.to_iso8601(Clock.today())}
        />
      </div>
      <div class="campo">
        <label for={f[:reason].id}>Justificativa da alteração</label>
        <textarea
          id={f[:reason].id}
          name={f[:reason].name}
          placeholder="Por que este horário está sendo alterado? Ficará registrado no histórico."
          required
        >{f[:reason].value}</textarea>
      </div>

      <div :if={@changeset.action} class="aviso aviso--erro" role="alert">
        <p :for={message <- error_messages(@changeset)} style="margin: 0;">{message}</p>
      </div>

      <button type="submit" class="btn">{@submit}</button>
      <a href={@cancel} class="btn btn--contorno">Cancelar</a>
    </.form>
    """
  end
end

defmodule UfvisionWeb.RegistrosHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.Formatters
  import UfvisionWeb.Pagination, only: [pagination: 1]
  import UfvisionWeb.TeamComponents, only: [saida_nao_verificada: 1]
  alias Ufvision.Accounts
  alias Ufvision.Attendance

  embed_templates "registros_html/*"

  @labels %{clock_in: "Entrada", clock_out: "Saída", reason: "Justificativa"}

  def error_messages(%Ecto.Changeset{} = changeset),
    do: UfvisionWeb.FormErrors.messages(changeset, @labels)

  @doc "Valor de um campo para o `<input type=\"datetime-local\">` (AAAA-MM-DDTHH:MM)."
  def datetime_value(%NaiveDateTime{} = value), do: Calendar.strftime(value, "%Y-%m-%dT%H:%M")
  def datetime_value(value) when is_binary(value), do: value
  def datetime_value(_other), do: ""

  @doc "Agora, em horário de Brasília, no formato do `max` do campo."
  def now_value, do: datetime_value(Ufvision.Clock.to_local_naive(DateTime.utc_now()))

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
      <div class="campo">
        <label for={f[:clock_in].id}>Entrada (horário de Brasília)</label>
        <input
          type="datetime-local"
          id={f[:clock_in].id}
          name={f[:clock_in].name}
          value={datetime_value(f[:clock_in].value)}
          max={now_value()}
          required
        />
      </div>
      <div class="campo">
        <label for={f[:clock_out].id}>Saída (horário de Brasília)</label>
        <input
          type="datetime-local"
          id={f[:clock_out].id}
          name={f[:clock_out].name}
          value={datetime_value(f[:clock_out].value)}
          max={now_value()}
          required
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

defmodule UfvisionWeb.SenhaHTML do
  use UfvisionWeb, :html

  embed_templates "senha_html/*"

  @doc "Os dois campos da senha nova, iguais em Minha conta e no link do e-mail."
  attr :form, :any, required: true

  def campos_nova_senha(assigns) do
    ~H"""
    <div class="campo">
      <label for={@form[:password].id}>Nova senha (mínimo 8 caracteres)</label>
      <input
        type="password"
        id={@form[:password].id}
        name={@form[:password].name}
        autocomplete="new-password"
        minlength="8"
        required
      />
    </div>
    <div class="campo">
      <label for={@form[:password_confirmation].id}>Repita a nova senha</label>
      <input
        type="password"
        id={@form[:password_confirmation].id}
        name={@form[:password_confirmation].name}
        autocomplete="new-password"
        minlength="8"
        required
      />
    </div>
    """
  end
end

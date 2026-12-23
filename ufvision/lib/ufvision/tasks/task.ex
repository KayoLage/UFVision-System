defmodule Ufvision.Tasks.Task do
  @moduledoc "Tarefa de um setor: um cartão do quadro."
  use Ecto.Schema
  import Ecto.Changeset

  alias Ufvision.{Clock, DateLimits}

  @statuses [:todo, :doing, :done]

  schema "tasks" do
    field :title, :string
    field :description, :string
    field :status, Ecto.Enum, values: @statuses, default: :todo
    # definida só pelo servidor (ver Ufvision.Tasks.move_task/4)
    field :position, :integer
    field :due_on, :date
    # definido só pelo servidor, ao chegar em "Concluído" (e apagado se sair de lá)
    field :completed_at, :utc_datetime
    field :sector, :string

    belongs_to :assignee, Ufvision.Accounts.User
    belongs_to :creator, Ufvision.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses

  @doc "Dados do formulário. Quem criou e a posição vêm do servidor, nunca daqui."
  def changeset(task, attrs, today \\ Clock.today()) do
    task
    |> cast(attrs, [:title, :description, :due_on, :sector, :assignee_id])
    |> update_change(:title, &trim/1)
    |> validate_required([:title, :sector], message: "é obrigatório")
    |> validate_length(:title, min: 3, message: "use pelo menos 3 caracteres")
    |> validate_length(:title, max: 120, message: "use no máximo 120 caracteres")
    |> validate_length(:description, max: 2000, message: "use no máximo 2000 caracteres")
    |> DateLimits.validate_from_today(:due_on, today)
    # acima do limite da coluna, a consulta estouraria antes de a chave estrangeira recusar
    |> validate_number(:assignee_id, less_than: 2 ** 63, message: "não existe")
    |> foreign_key_constraint(:sector, message: "não existe")
    |> foreign_key_constraint(:assignee_id, message: "não existe")
  end

  defp trim(nil), do: nil
  defp trim(value), do: String.trim(value)
end

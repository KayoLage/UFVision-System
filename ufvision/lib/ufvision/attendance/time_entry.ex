defmodule Ufvision.Attendance.TimeEntry do
  @moduledoc """
  Registro de ponto: uma visita à sede (entrada e, depois, saída).

  Enquanto `clock_out_at` é `nil`, o membro está "na sede". O banco garante
  (índice único parcial) que cada usuário tenha no máximo UM registro aberto.

  Horários são sempre gravados em UTC; a conversão para o fuso de Brasília
  acontece só na hora de exibir.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "time_entries" do
    field :clock_in_at, :utc_datetime
    field :clock_out_at, :utc_datetime
    # true quando o sistema fechou o registro por timeout (membro esqueceu a saída)
    field :auto_closed, :boolean, default: false

    # distância até a sede ao bater o ponto; a posição da pessoa não é guardada
    field :clock_in_distance_m, :integer
    field :clock_out_distance_m, :integer
    # nil: registro antigo, manual, corrigido ou fechado automaticamente
    field :clock_out_verified, :boolean

    belongs_to :user, Ufvision.Accounts.User
    has_many :edits, Ufvision.Attendance.EntryEdit

    timestamps(type: :utc_datetime)
  end

  @doc "Registrar entrada. O `user_id` vem do usuário logado, nunca do formulário."
  def clock_in_changeset(entry, attrs) do
    entry
    |> cast(attrs, [:user_id, :clock_in_at])
    |> validate_required([:user_id, :clock_in_at])
    |> foreign_key_constraint(:user_id)
    |> unique_constraint(:user_id,
      name: :time_entries_one_open_per_user_index,
      message: "já existe uma entrada em aberto"
    )
  end

  @doc "Registrar saída de um registro já existente."
  def clock_out_changeset(entry, attrs) do
    entry
    |> cast(attrs, [:clock_out_at])
    |> validate_required([:clock_out_at])
    |> check_constraint(:clock_out_at,
      name: :clock_out_after_clock_in,
      message: "a saída não pode ser anterior à entrada"
    )
  end
end

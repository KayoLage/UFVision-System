defmodule Ufvision.Attendance.EntryEdit do
  @moduledoc """
  Auditoria de ajustes de ponto: cada correção (`:edited`) ou registro criado
  manualmente (`:created`) por capitão geral ou de setor gera uma linha aqui, com
  o antes/depois e a justificativa. Nunca é editada nem apagada pela aplicação.
  """
  use Ecto.Schema

  schema "time_entry_edits" do
    field :action, Ecto.Enum, values: [:edited, :created]
    field :reason, :string
    field :old_clock_in_at, :utc_datetime
    field :old_clock_out_at, :utc_datetime
    field :new_clock_in_at, :utc_datetime
    field :new_clock_out_at, :utc_datetime

    belongs_to :time_entry, Ufvision.Attendance.TimeEntry
    belongs_to :editor, Ufvision.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end
end

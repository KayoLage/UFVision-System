defmodule Ufvision.Recruitment do
  @moduledoc """
  Processo seletivo: editais publicados pelo capitão geral e vistos por qualquer
  pessoa, inclusive sem login. A situação de cada um sai das datas, então o edital
  abre e encerra sozinho.
  """
  import Ecto.Query, warn: false

  alias Ufvision.Accounts.User
  alias Ufvision.{Clock, Repo}
  alias Ufvision.Recruitment.Notice

  def can_manage?(%User{role: role}), do: role == :captain
  def can_manage?(_visitor), do: false

  @doc "Do mais recente para o mais antigo."
  def list_notices, do: Repo.all(from n in Notice, order_by: [desc: n.opens_on, desc: n.id])

  def get_notice(id), do: Repo.get(Notice, id)

  @doc "Edital com inscrições abertas (o que encerra primeiro), ou `nil`."
  def open_notice(today \\ Clock.today()) do
    Repo.one(
      from n in Notice,
        where: n.opens_on <= ^today and n.closes_on >= ^today,
        order_by: [n.closes_on, n.id],
        limit: 1
    )
  end

  @doc "`:upcoming`, `:open` ou `:closed`."
  def status(%Notice{} = notice, today \\ Clock.today()) do
    cond do
      Date.before?(today, notice.opens_on) -> :upcoming
      Date.after?(today, notice.closes_on) -> :closed
      true -> :open
    end
  end

  def change_notice(%Notice{} = notice, attrs \\ %{}), do: Notice.changeset(notice, attrs)

  @doc "Publica um edital novo ou salva as mudanças de um que já existe."
  def save_notice(%User{} = user, %Notice{} = notice, attrs, today \\ Clock.today()) do
    if can_manage?(user) do
      notice
      |> Notice.changeset(attrs, today)
      |> Repo.insert_or_update(
        stale_error_field: :title,
        stale_error_message: "o edital foi excluído"
      )
    else
      {:error, :forbidden}
    end
  end

  def delete_notice(%User{} = user, %Notice{} = notice) do
    if can_manage?(user), do: Repo.delete(notice, allow_stale: true), else: {:error, :forbidden}
  end
end

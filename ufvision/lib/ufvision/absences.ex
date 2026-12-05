defmodule Ufvision.Absences do
  @moduledoc """
  Contexto das justificativas de falta.

  Regras:

    * Qualquer membro justifica a PRÓPRIA falta (o `user_id` vem da sessão).
    * Capitão e chefes de setor veem as justificativas de todos; os demais,
      só as suas (decidido aqui, via `Accounts.can_view_all?/1`).
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Absences.Justification

  @doc "Justificativas visíveis para `viewer`, da mais recente para a mais antiga."
  def list_justifications(%User{} = viewer) do
    query =
      from j in Justification,
        order_by: [desc: j.inserted_at, desc: j.id],
        preload: :user

    query =
      if Accounts.can_view_all?(viewer),
        do: query,
        else: from(j in query, where: j.user_id == ^viewer.id)

    Repo.all(query)
  end

  @doc "Changeset vazio para o formulário."
  def change_justification(attrs \\ %{}) do
    Justification.changeset(%Justification{}, attrs)
  end

  @doc """
  Registra a justificativa de `user`. Retorna `{:ok, justification}` ou
  `{:error, changeset}`.
  """
  def create_justification(%User{} = user, attrs, now \\ DateTime.utc_now()) do
    %Justification{user_id: user.id}
    |> Justification.changeset(attrs, now)
    |> Repo.insert()
  end
end

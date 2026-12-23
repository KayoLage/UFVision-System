defmodule Ufvision.Accounts.User do
  @moduledoc """
  Membro da equipe UFVision (quem pode fazer login na Área da equipe).

  Cargos (`role`), equivalentes ao `UFV.CARGOS` do front-end original:

    * `:captain`     – Capitão geral
    * `:sector_head` – Capitão de um setor (`sector` é o setor que comanda)
    * `:member`      – Membro
  """
  use Ecto.Schema
  import Ecto.Changeset

  @roles [:captain, :sector_head, :member]

  schema "users" do
    field :name, :string
    field :email, :string
    field :role, Ecto.Enum, values: @roles, default: :member
    field :sector, :string
    # senha provisória: obriga a trocar no próximo acesso (definido só pelo servidor)
    field :must_change_password, :boolean, default: false

    # `password` é VIRTUAL: existe só na struct em memória (vem do formulário)
    # e nunca é gravada. No banco fica apenas o hash.
    field :password, :string, virtual: true, redact: true
    field :password_hash, :string, redact: true

    has_many :time_entries, Ufvision.Attendance.TimeEntry
    has_many :absence_justifications, Ufvision.Absences.Justification

    timestamps(type: :utc_datetime)
  end

  def roles, do: @roles

  @doc "Changeset dos dados cadastrais (sem credenciais)."
  def changeset(user, attrs) do
    user
    |> cast(attrs, [:name, :email, :role, :sector])
    |> validate_required([:name, :email, :sector])
    |> validate_required([:role], message: "escolha o cargo na Capitania")
    |> update_change(:email, &normalize_email/1)
    |> validate_format(:email, ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/, message: "e-mail inválido")
    |> validate_length(:name, min: 2, max: 100)
    |> validate_length(:sector, min: 2, max: 50)
    |> unique_constraint(:email, message: "já está em uso")
    |> foreign_key_constraint(:sector, message: "não existe")
  end

  @doc "Changeset de cadastro: dados cadastrais + senha (com hash)."
  def registration_changeset(user, attrs) do
    user
    |> changeset(attrs)
    |> cast(attrs, [:password])
    |> validate_required([:password])
    |> validate_length(:password, min: 8, max: 100, message: "use de 8 a 100 caracteres")
    |> put_pass_hash()
  end

  @doc """
  Troca de senha. Com `confirmation: true`, exige `password_confirmation`
  igual (formulário de troca); sem ela, é a senha provisória gerada pelo servidor.
  Mínimo de 8 caracteres, igual ao cadastro.
  """
  def password_changeset(user, attrs, opts \\ []) do
    changeset =
      user
      |> cast(attrs, [:password])
      |> validate_required([:password], message: "é obrigatória")
      |> validate_length(:password, min: 8, max: 100, message: "use de 8 a 100 caracteres")

    changeset =
      if opts[:confirmation],
        do:
          validate_confirmation(changeset, :password,
            required: true,
            message: "as senhas não conferem"
          ),
        else: changeset

    put_pass_hash(changeset)
  end

  # Só calcula o hash (caro, de propósito) se o changeset já estiver válido.
  defp put_pass_hash(%Ecto.Changeset{valid?: true, changes: %{password: pass}} = changeset) do
    put_change(changeset, :password_hash, Pbkdf2.hash_pwd_salt(pass))
  end

  defp put_pass_hash(changeset), do: changeset

  defp normalize_email(email), do: email |> String.trim() |> String.downcase()
end

defmodule Ufvision.Accounts.User do
  @moduledoc """
  Membro da equipe UFVision (quem pode fazer login na Área da equipe).

  Cargos (`role`), equivalentes ao `UFV.CARGOS` do front-end original:

    * `:captain`     – Capitão geral
    * `:sector_head` – Capitão de um setor (`sector` é o setor que comanda)
    * `:member`      – Membro
    * `:advisor`     – Orientador: acompanha tudo sem alterar nada, e não tem setor
  """
  use Ecto.Schema
  import Ecto.Changeset

  @roles [:captain, :sector_head, :member, :advisor]

  schema "users" do
    field :name, :string
    field :email, :string
    field :role, Ecto.Enum, values: @roles, default: :member
    field :sector, :string
    # matrícula na UFV (texto: é um código, não uma quantidade)
    field :registration_number, :string
    # como a pessoa quer ser chamada no site; sem ele, vale `name`, o nome completo
    field :display_name, :string
    # muda a cada foto (`nil` = sem foto); a imagem fica em `Accounts.Photo`
    field :photo_version, :string
    # senha provisória: obriga a trocar no próximo acesso (definido só pelo servidor)
    field :must_change_password, :boolean, default: false
    # quando a pessoa saiu da equipe (`nil` = conta ativa); o histórico dela fica
    field :deactivated_at, :utc_datetime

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
    |> registration_number_changeset(attrs)
    |> validate_required([:name, :email])
    |> validate_required([:role], message: "escolha o cargo na Capitania")
    |> validate_sector()
    |> update_change(:email, &normalize_email/1)
    |> validate_format(:email, ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/, message: "e-mail inválido")
    |> validate_length(:name, min: 2, max: 100)
    |> validate_length(:sector, min: 2, max: 50)
    |> unique_constraint(:email, message: "já está em uso")
    |> foreign_key_constraint(:sector, message: "não existe")
  end

  defp validate_sector(changeset) do
    if get_field(changeset, :role) == :advisor,
      do: put_change(changeset, :sector, nil),
      else: validate_required(changeset, [:sector])
  end

  @doc "O que a própria pessoa edita em Minha conta."
  def profile_changeset(user, attrs) do
    user
    |> cast(attrs, [:name, :display_name])
    |> update_change(:name, &squish/1)
    |> update_change(:display_name, &squish/1)
    |> validate_required([:name], message: "é obrigatório")
    |> validate_length(:name, min: 2, max: 100, message: "use de 2 a 100 caracteres")
    |> validate_length(:display_name, min: 2, max: 30, message: "use de 2 a 30 caracteres")
    |> registration_number_changeset(attrs)
  end

  defp squish(nil), do: nil
  defp squish(text), do: text |> String.split() |> Enum.join(" ")

  defp registration_number_changeset(user, attrs) do
    user
    |> cast(attrs, [:registration_number])
    |> update_change(:registration_number, &(&1 && String.trim(&1)))
    |> validate_format(:registration_number, ~r/\A\d{3,10}\z/,
      message: "use só os números (de 3 a 10)"
    )
    |> unique_constraint(:registration_number, message: "já está em outra conta")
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
  igual (formulário de troca) e recusa as fáceis de adivinhar; sem ela, é a senha
  provisória gerada pelo servidor. Mínimo de 8 caracteres, igual ao cadastro.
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
          changeset
          |> validate_hard_to_guess()
          |> validate_confirmation(:password, required: true, message: "as senhas não conferem"),
        else: changeset

    put_pass_hash(changeset)
  end

  # Palavras que alguém de fora tentaria primeiro.
  @obvious ~w(ufvision ufv vicosa drone jacare senha password mudar trocar teste admin capitao
              membro software hardware mecanica gestao qwerty asdf zxcv abcd abc brasil futebol
              flamengo cruzeiro corinthians palmeiras atletico amor iloveyou welcome)

  # Tirando essas palavras, o nome, o e-mail, os números e os símbolos, precisam sobrar
  # pelo menos 4 letras diferentes.
  defp validate_hard_to_guess(changeset) do
    [local | _] = String.split(changeset.data.email, "@")

    personal =
      "#{changeset.data.name} #{local}"
      |> plain()
      |> String.split(~r/[^a-z]+/, trim: true)
      |> Enum.filter(&(String.length(&1) > 2))

    words = Enum.sort_by(@obvious ++ personal, &String.length/1, :desc)

    validate_change(changeset, :password, fn :password, password ->
      left = password |> plain() |> String.replace(words, "") |> String.replace(~r/[^a-z]/, "")

      if left |> String.graphemes() |> Enum.uniq() |> length() >= 4,
        do: [],
        else: [
          password:
            "é fácil de adivinhar: evite o seu nome, \"ufvision\", palavras comuns e só números"
        ]
    end)
  end

  # minúsculas e sem acentos
  @doc "Texto sem maiúsculas nem acentos, para comparar."
  def plain(text),
    do: text |> String.downcase() |> String.normalize(:nfd) |> String.replace(~r/\p{Mn}/u, "")

  # Só calcula o hash (caro, de propósito) se o changeset já estiver válido.
  defp put_pass_hash(%Ecto.Changeset{valid?: true, changes: %{password: pass}} = changeset) do
    put_change(changeset, :password_hash, Pbkdf2.hash_pwd_salt(pass))
  end

  defp put_pass_hash(changeset), do: changeset

  defp normalize_email(email), do: email |> String.trim() |> String.downcase()
end

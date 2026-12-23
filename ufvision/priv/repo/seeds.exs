# Dados iniciais para DESENVOLVIMENTO (as contas de demonstração do front-end).
#
#     mix run priv/repo/seeds.exs      (ou:  mix ecto.setup / mix ecto.reset)
#
# ATENÇÃO: a senha "12345678" é só para ambiente local. NUNCA use em produção.

if Mix.env() == :prod, do: raise("seeds.exs é só para desenvolvimento")

alias Ufvision.Repo
alias Ufvision.Accounts.User

demo_users = [
  %{name: "Kayo Lage", email: "capitao@ufvision.com", role: :captain, sector: "Capitania"},
  %{
    name: "Thúlio Fernandes",
    email: "software@ufvision.com",
    role: :sector_head,
    sector: "Software"
  },
  %{
    name: "Leonardo Scala",
    email: "mecanica@ufvision.com",
    role: :sector_head,
    sector: "Mecânica"
  },
  %{name: "Matheus Souza", email: "membro@ufvision.com", role: :member, sector: "Hardware"},
  %{name: "Orientador Demonstração", email: "orientador@ufvision.com", role: :advisor}
]

for attrs <- demo_users do
  # Idempotente: rodar o seed duas vezes não duplica usuários.
  if is_nil(Repo.get_by(User, email: attrs.email)) do
    %User{}
    |> User.registration_changeset(Map.put(attrs, :password, "12345678"))
    |> Repo.insert!()

    IO.puts("Usuário criado: #{attrs.email}")
  else
    IO.puts("Já existe:      #{attrs.email}")
  end
end

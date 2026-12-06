defmodule Ufvision.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  @app :ufvision

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  @doc """
  Cria o PRIMEIRO capitão em produção, lendo os dados de variáveis de ambiente:

    * `ADMIN_EMAIL`    – obrigatório
    * `ADMIN_PASSWORD` – obrigatório (8 a 100 caracteres)
    * `ADMIN_NAME`     – opcional (padrão: "Capitão")
    * `ADMIN_SECTOR`   – opcional (padrão: "Capitania")

  Idempotente e seguro para rodar em TODO deploy (é chamado pelo build.sh):
  sem as variáveis não faz nada, e se o e-mail já existe não altera a conta
  (nem a senha). A conta nasce com `must_change_password`, então a senha das
  variáveis só serve para o primeiro acesso.

  Sem Shell no Render (plano gratuito), este é o jeito de criar a conta inicial.
  Também roda numa release: `bin/ufvision eval "Ufvision.Release.seed_admin()"`.
  """
  def seed_admin do
    load_app()

    {:ok, result, _} =
      Ecto.Migrator.with_repo(Ufvision.Repo, fn _repo -> ensure_admin(System.get_env()) end)

    case result do
      {:ok, :created, user} ->
        IO.puts("seed_admin: capitão criado (#{user.email}).")

      {:ok, :exists, email} ->
        IO.puts("seed_admin: #{email} já existe; nada foi alterado.")

      {:ok, :skipped} ->
        IO.puts("seed_admin: ADMIN_EMAIL/ADMIN_PASSWORD não definidos; nada a fazer.")

      {:error, changeset} ->
        # Falha o build: melhor descobrir agora que a senha/e-mail são inválidos.
        # Nunca imprime a senha (o campo é `redact` e só listamos os erros).
        raise "seed_admin: dados inválidos: #{inspect(errors(changeset))}"
    end

    :ok
  end

  @doc """
  Núcleo do `seed_admin/0`, com o ambiente passado como mapa (para testes).
  Espera o Repo já iniciado. Retorna `{:ok, :created, user}`,
  `{:ok, :exists, email}`, `{:ok, :skipped}` ou `{:error, changeset}`.
  """
  def ensure_admin(env) when is_map(env) do
    email = env |> Map.get("ADMIN_EMAIL", "") |> String.trim() |> String.downcase()
    password = Map.get(env, "ADMIN_PASSWORD", "")

    cond do
      email == "" or password == "" ->
        {:ok, :skipped}

      Ufvision.Repo.get_by(Ufvision.Accounts.User, email: email) ->
        {:ok, :exists, email}

      true ->
        attrs = %{
          name: present(env["ADMIN_NAME"]) || "Capitão",
          email: email,
          password: password,
          role: :captain,
          sector: present(env["ADMIN_SECTOR"]) || "Capitania"
        }

        %Ufvision.Accounts.User{}
        |> Ufvision.Accounts.User.registration_changeset(attrs)
        |> Ecto.Changeset.put_change(:must_change_password, true)
        |> Ufvision.Repo.insert()
        |> case do
          {:ok, user} -> {:ok, :created, user}
          {:error, changeset} -> {:error, changeset}
        end
    end
  end

  defp present(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp present(_), do: nil

  defp errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, _opts} -> msg end)
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    # Many platforms require SSL when connecting to the database
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end
end

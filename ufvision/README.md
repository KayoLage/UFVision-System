# UFVision — sistema da equipe

Área da equipe de drones autônomos da UFV: **bater ponto**, **horas de sede** e
**justificativa de faltas**, mais as páginas públicas (início, sobre, apoie e contato).
Projeto da disciplina INF321 (back-end) em **Elixir + Phoenix 1.8 + Ecto/PostgreSQL**.

## Como rodar (desenvolvimento)

Requisitos: Elixir/Erlang e PostgreSQL (usuário `postgres`, senha `postgres`, como em `config/dev.exs`).

```bash
mix setup            # dependências, banco, migrations e contas de demonstração
mix phx.server       # http://localhost:4000
mix test             # suíte completa
```

Contas de demonstração (somente dev; senha `123456`):

| E-mail | Cargo |
|---|---|
| capitao@ufvision.com | Capitão |
| software@ufvision.com | Chefe de setor |
| mecanica@ufvision.com | Chefe de setor |
| membro@ufvision.com | Membro |

## Regras de negócio

- **Ponto:** no máximo um registro aberto por membro (garantido por índice único no banco).
  "Hoje", "semana" (começa no domingo) e "mês" usam o horário de Brasília; o banco guarda UTC.
- **Horas e faltas:** capitão e chefes de setor veem a equipe toda; membros veem só o que é seu.
  A regra vive nos contextos (`Attendance`, `Absences`, `Accounts.can_view_all?/1`), não nos controllers.
- **Faltas:** a data da reunião não pode ser futura (pelo dia de Brasília) e o motivo exige 10+ caracteres.
- **Contato:** mensagens ficam na tabela `contact_messages` (consulta por `Ufvision.Contact.list_messages/0`).

## Estrutura

```
lib/ufvision/        regras de negócio: Accounts, Attendance, Absences, Contact, Clock, RateLimiter
lib/ufvision_web/    camada web: router, Auth (plug), controllers, templates HEEx, layouts
priv/repo/           migrations e seeds
priv/static/css/     CSS original da UFVision
test/                testes de contexto, de controller e de acesso/segurança
```

## Segurança

- Senhas com hash Pbkdf2; mensagens de login iguais para e-mail inexistente e senha errada.
- Sessão em cookie assinado, `HttpOnly`, `SameSite=Lax`, validade de 12 horas; sessão renovada no login.
- CSRF em todos os formulários; HTML sempre escapado nos templates.
- Limite de tentativas: login (5 por e-mail / 10 min) e contato (5 por IP / 10 min), em memória (`RateLimiter`).
  Atrás de proxy o IP visto pode ser o do proxy, e o limite do contato vira um teto global.
- Produção: `force_ssl` (redireciona para HTTPS, ativa HSTS e marca cookies como `Secure`).

## Produção (checklist)

- Definir `SECRET_KEY_BASE`, `DATABASE_URL` e `PHX_HOST` (lidos em `config/runtime.exs`).
- **Não** rodar `priv/repo/seeds.exs` em produção (contém senhas de demonstração); criar os usuários reais com
  `Ufvision.Accounts.register_user/1` no console da release.
- Rodar as migrations: `mix ecto.migrate` (ou o comando equivalente da release).

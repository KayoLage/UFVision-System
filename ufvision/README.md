# UFVision — sistema da equipe

Área da equipe de drones autônomos da UFV: **bater ponto**, **horas de sede**, **correção de registros**,
**justificativa de faltas** e **gestão de membros**, mais as páginas públicas (início, sobre, apoie e contato).
Projeto da disciplina INF321 em **Elixir + Phoenix 1.8 + Ecto/PostgreSQL**, com front-end em HTML, CSS e
JavaScript puro.

## Como rodar (desenvolvimento)

Requisitos: Elixir/Erlang e PostgreSQL (usuário `postgres`, senha `postgres`, como em `config/dev.exs`).

```bash
mix setup            # dependências, banco, migrations e contas de demonstração
mix phx.server       # http://localhost:4000
mix test             # suíte completa
mix precommit        # compila sem avisos, formata e roda os testes (usar antes de subir)
```

Depois de um `git pull`, rode `mix ecto.migrate` se houver migrations novas.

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
- **Saída automática:** um registro aberto há mais de 12 horas é fechado com saída = entrada + 12h e marcado
  como `auto_closed` ("ajustado automaticamente" na tela). O fechamento acontece ao consultar ou registrar ponto.
- **Histórico:** paginado, 30 registros por página (`?pagina=N`).
- **Horas e faltas:** capitão e chefes de setor veem a equipe toda; membros veem só o que é seu.
  A regra vive nos contextos (`Attendance`, `Absences`, `Accounts`), não nos controllers.
- **Correção de registros:** o capitão corrige registros de qualquer membro; o chefe de setor, só de membros do
  próprio setor; ninguém corrige os próprios registros. Exige justificativa (10+ caracteres); a entrada não pode
  ser futura, a saída deve ser depois da entrada, a duração máxima é de 24h e não pode haver sobreposição com outros
  registros. Cada criação ou alteração fica gravada em `time_entry_edits` (quem, quando, valores antigos e novos,
  motivo).
- **Membros:** não há cadastro público. O capitão cadastra qualquer cargo; o chefe de setor cadastra só membros do
  próprio setor. O sistema gera uma senha provisória, mostrada uma única vez, e o membro é obrigado a trocá-la no
  primeiro acesso (`must_change_password`). Quem gerencia o membro pode redefinir a senha dele (gera nova provisória).
  Senhas novas têm no mínimo 8 caracteres.
- **Faltas:** a data da reunião não pode ser futura (pelo dia de Brasília) e o motivo exige 10+ caracteres.
- **Contato:** mensagens ficam na tabela `contact_messages` (consulta por `Ufvision.Contact.list_messages/0` ou
  direto no banco). Ainda não há tela de leitura nem envio por e-mail.

## Estrutura

```
lib/ufvision/            regras de negócio: Accounts, Attendance (+ EntryForm, EntryEdit), Absences,
                         Contact, Clock, RateLimiter
lib/ufvision_web/        camada web: router, Auth (plugs), controllers, templates HEEx, layouts,
                         Pagination
priv/repo/               migrations e seeds
priv/static/css/         estilos (base.css: tokens de cor dos temas claro/escuro e componentes;
                         pages.css: páginas)
priv/static/images/      logo, fotos da equipe (fotos/) e logos de patrocinadores (patrocinadores/)
priv/static/fonts/       Montserrat 800 da marca "UFVISION" (licença SIL OFL em OFL-Montserrat.txt)
assets/js/ufvision.js    JavaScript puro: tema claro/escuro, carrossel, copiar chave Pix, menu
test/                    testes de contexto, de controller e de acesso/segurança
```

## Segurança

- Senhas com hash PBKDF2-SHA512 com salt individual; mensagens de login iguais para e-mail inexistente e senha errada.
- Sessão em cookie assinado, `HttpOnly`, `SameSite=Lax`, validade de 12 horas; sessão renovada no login e na troca de senha.
- CSRF em todos os formulários; HTML sempre escapado nos templates.
- Permissões checadas no servidor (contextos), não só escondidas na interface.
- Limite de tentativas, em memória (`RateLimiter`): login (5 por e-mail / 10 min), troca de senha
  (5 por usuário / 10 min) e contato (5 por IP / 10 min). Atrás de proxy o IP visto pode ser o do proxy,
  e o limite do contato vira um teto global.
- Página da senha provisória enviada com `Cache-Control: no-store`.
- Produção: `force_ssl` (redireciona para HTTPS, ativa HSTS e marca cookies como `Secure`).

## Produção (checklist)

- Definir `SECRET_KEY_BASE`, `DATABASE_URL` e `PHX_HOST` (lidos em `config/runtime.exs`).
- Rodar as migrations: `mix ecto.migrate` (ou o comando equivalente da release).
- **Não** rodar `priv/repo/seeds.exs` em produção (contém senhas de demonstração).
- Criar só o primeiro capitão pelo console da release; os demais membros são cadastrados por ele no site
  (menu **Membros**):

  ```elixir
  Ufvision.Accounts.register_user(%{name: "Nome", email: "email@ufv.br", password: "senha-forte",
                                    role: :captain, sector: "Capitania"})
  ```

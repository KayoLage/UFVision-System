# UFVision — sistema da equipe

Site e área da equipe de drones autônomos da UFV: **ponto**, **horas**, **faltas**, **tarefas**, **reuniões**,
**calendário**, **desempenho** e **gestão de membros**, mais as páginas públicas (início, sobre, processo seletivo e
apoie). Feito em **Elixir + Phoenix 1.8 + Ecto/PostgreSQL**; as telas interativas usam **Phoenix LiveView**, e o
restante, HTML, CSS e JavaScript puro.

## Como rodar (desenvolvimento)

Requisitos: Elixir/Erlang e PostgreSQL (usuário `postgres`, senha `postgres`, como em `config/dev.exs`).

```bash
mix setup            # dependências, banco, migrations e contas de demonstração
mix phx.server       # http://localhost:4000
mix test             # suíte completa
mix precommit        # compila sem avisos, formata e roda os testes (usar antes de subir)
```

Depois de um `git pull`, rode `mix ecto.migrate` se houver migrations novas.

Para ver o site cheio (pessoas fictícias, pontos, tarefas e reuniões dos últimos meses), rode
`mix run priv/repo/demo.exs`. Só para desenvolvimento.

Contas de demonstração (somente dev; senha `12345678`):

| E-mail | Cargo |
|---|---|
| capitao@ufvision.com | Capitão Geral |
| software@ufvision.com | Capitão Software |
| mecanica@ufvision.com | Capitão Mecânica |
| membro@ufvision.com | Membro |
| orientador@ufvision.com | Orientador |

## Regras de negócio

- **Ponto:** no máximo um registro aberto por membro (garantido por índice único no banco).
  "Hoje", "semana" (começa no domingo) e "mês" usam o horário de Brasília; o banco guarda UTC.
- **Localização:** a entrada só é aceita no raio da sede (coordenadas e raio de 200 m em `config/config.exs`; o erro
  do GPS desconta até 50 m, e localização com erro acima de 200 m é recusada). A saída é sempre aceita, mas aparece como
  "saída não verificada" se a pessoa estiver longe ou sem localização. Só a distância é guardada, nunca a posição. O
  navegador só informa a localização em HTTPS ou em `localhost`.
- **Saída automática:** um registro aberto há mais de 12 horas é fechado com saída = entrada + 12h e marcado
  como `auto_closed` ("ajustado automaticamente" na tela). O fechamento acontece ao consultar ou registrar ponto.
- **Histórico:** paginado, 30 registros por página (`?pagina=N`).
- **Horas e faltas:** os capitães (geral e de setor) e o orientador veem a equipe toda; membros veem só o que é seu.
  A regra vive nos contextos (`Attendance`, `Absences`, `Accounts`), não nos controllers.
- **Orientador:** cargo sem setor, dado só pelo capitão geral, e pode haver vários. Vê tarefas, reuniões, horas, faltas e
  o desempenho de todos, mas não altera nada: não bate ponto, não recebe tarefa e não entra na média da equipe.
- **Correção de registros:** o capitão geral corrige registros de qualquer membro; o capitão de setor, só de membros do
  próprio setor; ninguém corrige os próprios registros. Exige justificativa (10+ caracteres); a entrada não pode
  ser futura, a saída deve ser depois da entrada, a duração máxima é de 24h e não pode haver sobreposição com outros
  registros. Cada criação ou alteração fica gravada em `time_entry_edits` (quem, quando, valores antigos e novos,
  motivo).
- **Membros:** não há cadastro público. O capitão geral escolhe um dos setores e, na Capitania, o cargo
  (Capitão Geral, Capitão Software, ...); o capitão de setor cadastra só membros do
  próprio setor. Só o capitão geral troca o setor e o cargo de alguém, e nunca o próprio. Existe
  um só capitão geral e um só capitão por setor: pôr alguém num cargo ocupado é uma substituição, e quem sai vira
  membro. Ao passar o cargo de capitão geral, ele escolhe em que setor vai ficar. O sistema gera uma senha provisória, mostrada uma única vez, e o membro é obrigado a trocá-la no
  primeiro acesso (`must_change_password`). Quem gerencia o membro pode redefinir a senha dele (gera nova provisória).
  A troca da própria senha, em **Minha conta**, não pede a atual, mas recusa uma igual a ela. Não há recuperação por e-mail.
  Senhas novas têm no mínimo 8 caracteres e não podem ser óbvias (nome, "ufvision", palavras comuns, só números).
  Quem gerencia o membro também pode desativar a conta de quem saiu da equipe, digitando o nome de usuário da pessoa
  para confirmar: ela sai do site na hora, o cargo que tivesse fica vago, e as horas, faltas e tarefas continuam
  guardadas. Dá para reativar no fim da lista de membros; a pessoa volta como membro, com a mesma senha.
  A matrícula UFV (`registration_number`) é opcional: entra no cadastro ou em **Minha conta**, onde cada um corrige a
  própria; só os capitães a veem, na lista de membros.
- **Datas:** prazo de tarefa, reunião e edital não podem ser no passado; falta e ponto não podem ser no futuro; e
  nenhuma pode ficar a mais de 2 anos de hoje (`Ufvision.DateLimits`). Só se confere a data que mudou, então dá para
  corrigir o texto de algo antigo.
- **Faltas:** podem apontar para uma reunião marcada de um setor da pessoa (de hoje ou dos últimos 60 dias, uma
  justificativa por reunião) ou só para uma data. A data da reunião não pode ser futura (pelo dia de Brasília) e o motivo exige 10+ caracteres.
- **Tarefas:** todos veem o quadro de todos os setores. O membro cria e move tarefas do próprio setor; o capitão de setor
  também edita e exclui as do seu, e participa das da Capitania; o capitão geral faz tudo em qualquer setor. O responsável é sempre alguém do setor da tarefa.
- **Desempenho:** todos veem o próprio e o da equipe toda. O de outra pessoa, o capitão geral vê de qualquer uma e o
  capitão de setor, só dos membros do seu; as horas por setor, só o capitão geral. O de uma pessoa vem comparado com a
  média da equipe no mesmo período. A tarefa conta no dia em que chegou a "Concluído" (`completed_at`), para quem é o
  responsável; voltar a tarefa apaga a entrega.
- **Reuniões:** os capitães marcam e convidam qualquer combinação de setores; quem marcou e o capitão geral
  editam e cancelam. Todos veem todas. Ao marcar, dá para repetir toda semana, a cada 2 semanas ou todo mês (no mesmo
  dia da semana, ex.: toda 2ª quarta) até uma data. Cada data vira uma reunião própria, com a sua pauta e as suas
  faltas; editar e cancelar vale só para ela ou também para as próximas.
- **Setores:** ficam na tabela `sectors` (nome e cor). Não há tela para criar setor.
- **Processo Seletivo:** só o capitão geral publica, edita e exclui editais (`/processo-seletivo/editais`);
  o resto da equipe acompanha na mesma página, só para leitura, e o público vê `/processo-seletivo`. A situação
  (em breve, aberto, encerrado) sai das datas, e o último dia de inscrição ainda conta como aberto. O PDF fica fora do
  site (ex.: Google Drive); aqui vai só o link.
- **Contato:** o formulário da página inicial grava em `contact_messages` (até 5 envios por visitante a cada 10 minutos). Só o
  capitão lê e apaga, em Mensagens. Não há aviso por e-mail quando chega mensagem.

## Estrutura

```
lib/ufvision/            regras de negócio: Accounts, Attendance (+ EntryForm, EntryEdit), Absences, Tasks, Meetings,
                         Performance, Recruitment, Contact, Clock, DateLimits, Headquarters, RateLimiter
lib/ufvision_web/        camada web: router, Auth, plugs de segurança, controllers, templates HEEx, layouts
lib/ufvision_web/live/   telas LiveView: ponto, tarefas, reuniões, calendário, desempenho, mensagens e editais
priv/repo/               migrations, seeds e dados de exemplo (demo.exs)
priv/static/css/         estilos (base.css: tokens de cor dos temas claro/escuro e componentes;
                         pages.css: páginas; quadro.css: tarefas, calendário, janelas e avatares)
priv/static/images/      logo, fotos da equipe (fotos/) e logos de patrocinadores (patrocinadores/)
priv/static/fonts/       Orbitron 800 da marca "UFVISION" (licença SIL OFL em OFL-Orbitron.txt)
assets/js/               ufvision.js (tema, carrossel, menu, foto...), quadro.js (arrastar tarefas), ponto.js (localização)
test/                    testes de contexto, de controller, de tela e de segurança
```

## Segurança

- Senhas com hash PBKDF2-SHA512 com salt individual; mensagens de login iguais para e-mail inexistente e senha errada.
- Sessão em cookie assinado, `HttpOnly`, `SameSite=Lax`, sessão renovada no login e na troca de senha.
  O servidor confere a validade de 12 horas e encerra as sessões abertas quando a senha muda ou é redefinida.
- CSRF em todos os formulários; HTML sempre escapado nos templates.
- Um só capitão geral e um só capitão por setor, garantidos também por restrições no banco.
- Permissões checadas no servidor (contextos), não só escondidas na interface.
- Limite de tentativas, em memória (`RateLimiter`), a cada 10 min: login (5 por e-mail e 50 erros por endereço), troca
  de senha (5 por usuário) e contato (5 por endereço).
- Pedidos forjados: parâmetros fora do formato são recusados na entrada (`UfvisionWeb.Plugs.SafeParams`), e as telas
  ignoram eventos que não conhecem. Ao criar rota, formulário ou tela, inclua em `forged_requests_test.exs`.
- Política de conteúdo (CSP): o navegador só executa os scripts do próprio site (`UfvisionWeb.Plugs.SecurityHeaders`).
- Páginas da equipe enviadas com `Cache-Control: no-store`: depois de sair, o botão Voltar não as mostra.
- Dados pessoais: e-mail e matrícula só para quem administra a conta; motivo de falta, para capitães e orientador;
  mensagens do site, só para o Capitão Geral. `privacy_test.exs` confere todas as rotas do router, inclusive as novas.
- Produção: `force_ssl` (redireciona para HTTPS, ativa HSTS e marca cookies como `Secure`).

## Produção (checklist)

- Definir `SECRET_KEY_BASE`, `DATABASE_URL` e `PHX_HOST` (lidos em `config/runtime.exs`). `PHX_HOST` precisa ser o
  endereço real do site, senão o WebSocket do LiveView é recusado; no Render, sem ele, vale o endereço `onrender.com`.
- Rodar as migrations: `mix ecto.migrate` (ou o comando equivalente da release).
- `priv/repo/seeds.exs` e `demo.exs` (contas de demonstração) se recusam a rodar em produção.
- Definir `ADMIN_EMAIL`, `ADMIN_PASSWORD` e, se quiser, `ADMIN_NAME`: o deploy cria essa conta como Capitão Geral, que
  troca a senha no primeiro acesso e cadastra os demais em **Equipe > Membros** (`Ufvision.Release.seed_admin/0`).
  Se o e-mail já tem conta, nada muda; se for um e-mail novo, ele assume o cargo e quem era Capitão Geral vira membro.
  Para entregar o cargo a outra pessoa, use **Alterar cargo** depois que ela já tiver entrado no site.

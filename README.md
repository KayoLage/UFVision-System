# UFVision System

Aplicação web da **UFVision**, equipe de competição de drones autônomos da Universidade Federal de Viçosa. O sistema divulga a equipe para o público externo e apoia a organização interna dos membros.

Projeto final da disciplina **INF 321 — Desenvolvimento de Sistemas Web** (UFV).

**Integrantes:** Kayo Lage, Thúlio Fernandes, Leonardo Scala e Matheus Souza.

## Funcionalidades (MVP)

**Público**
- Página inicial: marca da equipe, carrossel de fotos, "Quem somos", setores (Software, Capitania, Gestão, Mecânica e Hardware), contato (redes sociais, e-mail com botão de copiar e formulário, lido pelo capitão em Mensagens)
- Sobre a UFVision: história, orientadores, missão, visão, valores, linha do tempo e fotos
- Processo Seletivo: edital aberto, com links para ler e se inscrever, e editais anteriores; a home avisa enquanto há inscrições abertas
- Apoie: doações via Pix, por QR Code ou chave (informativo, sem pagamento integrado), patrocínio e patrocinadores atuais
- Tema claro e escuro (segue o sistema; a escolha fica salva no navegador)

**Área da equipe (após login)**
- Login com hierarquia de cargos (capitão geral, capitão de setor, membro)

- Funções por cargo:
  - Membro: bate seu ponto, visualiza seu registro e seu histórico de ponto e suas justificativas, envia justificativa de falta e altera sua própria senha, também pelo link de "Esqueceu a senha?" enviado por e-mail.
  - Capitão de setor (faz parte da Capitania): visualiza o registro de ponto e as justificativas de todos os membros, corrige ponto e altera senha de membros do setor e cria novos membros para o setor, além das funções de Membro.
  - Capitão Geral: corrige ponto e altera senha de todos os membros e cria novos membros para qualquer equipe, além das funções de Capitão de setor.

- Bater ponto: entrada só na sede, conferida pela localização do navegador; saída com localização, resumo de horas e histórico paginado; saída automática após 12 horas sem registrar a saída
- Horas de sede: contribuição de cada membro por semana, mês ou total (visão da equipe restrita aos capitães)
- Correção de registros de ponto pelo capitão geral (qualquer membro) ou capitão de setor (membros do próprio setor), com justificativa obrigatória e histórico de alterações
- Quadro de tarefas (Kanban) por setor: um card por setor, com resumo e progresso, que abre e mostra o quadro dele; cartões com responsável e prazo, arrastar entre "A fazer", "Em andamento" e "Concluído", com atualização ao vivo para quem está com o quadro aberto
- Desempenho: gráficos de tarefas entregues e horas na sede (semana, mês, semestre, ano ou tudo), individuais e da equipe toda, para todos os membros; o capitão geral também vê os de cada pessoa, e o capitão de setor, os dos membros do seu setor
- Reuniões: os capitães marcam para um, alguns ou todos os setores, presencial, online ou os dois, com pauta e observações; aparecem na página Reuniões, com filtro por setor
- Calendário: prazos das tarefas e reuniões por mês, semana ou dia, com filtro por setor
- Aplicativo no celular: o site pode ser instalado pelo navegador ("Adicionar à tela inicial"); precisa de internet
- Justificativa de faltas em reuniões, ligada à reunião marcada ou só a uma data
- Editais do Processo Seletivo: publicados pelo Capitão Geral; abrem e encerram sozinhos pelas datas
- Gestão de membros: cadastro feito só pelos capitães, com setores predefinidos (não há cadastro público), troca de setor e cargo pelo Capitão Geral, matrícula UFV opcional, nome de exibição e foto opcionais em Minha conta, senha provisória com troca obrigatória no primeiro acesso, troca de senha e redefinição de senha

Funcionalidades como galeria e doações com pagamento integrado fazem parte da visão futura do produto e não estão no MVP.

## Tecnologias

- **Front-end:** Phoenix LiveView nas telas interativas da área da equipe; HTML, CSS e JavaScript puro no restante (a entrega da disciplina foi feita sem frameworks)
- **Back-end:** Elixir + Phoenix 1.8, Ecto e PostgreSQL

## Como executar

Requisitos: Elixir/Erlang e PostgreSQL (usuário `postgres`, senha `postgres`).

```bash
cd ufvision
mix setup         # dependências, banco, migrations e contas de demonstração
mix phx.server    # http://localhost:4000
```

Depois de atualizar o código (`git pull`), rode `mix ecto.migrate` para aplicar as migrations novas.

### E-mail

O link de "Esqueceu a senha?" é enviado pelo [Brevo](https://www.brevo.com). Ele depende de duas variáveis de ambiente:

| Variável | Conteúdo |
|---|---|
| `BREVO_API_KEY` | chave de API criada no Brevo |
| `MAIL_FROM` | endereço do remetente, confirmado no Brevo |

Sem elas, em desenvolvimento os e-mails ficam em http://localhost:4000/dev/mailbox, e em produção a página orienta a pedir
uma senha provisória ao capitão. Para enviar de verdade no computador, coloque as duas em `ufvision/.env` (ignorado pelo
git) e inicie com `set -a; . ./.env; set +a; mix phx.server`.

### Contas de demonstração

Somente em desenvolvimento. Senha `12345678` para todas:

| Cargo | E-mail |
|---|---|
| Capitão | `capitao@ufvision.com` |
| Capitão Software | `software@ufvision.com` |
| Capitão Mecânica | `mecanica@ufvision.com` |
| Membro | `membro@ufvision.com` |

## Testes

**Unitários e de integração (ExUnit):** regras de negócio e requisições HTTP simuladas.

```bash
cd ufvision
mix test
```

**End-to-end (Playwright):** abrem um Chromium de verdade e testam o que depende de
JavaScript e do navegador: botões Copiar, carrossel, tema escuro, menu no celular, login/logout,
bater ponto e o fluxo "capitão cria membro → membro troca a senha provisória". Requisitos: Node.js
e o PostgreSQL local. O Playwright sobe sozinho o servidor na porta 4100, com um banco próprio
(`ufvision_e2e`) recriado a cada execução; o banco de desenvolvimento não é alterado.

```bash
cd e2e
npm install
npx playwright install chromium   # só na primeira vez
npm test                          # ou: npm run test:ui (modo interativo)
npm run report                    # relatório HTML da última execução
```

No GitHub Actions os dois rodam a cada commit; o deploy no Render só acontece se ambos passarem.

## Estrutura

```
├── ufvision/     Aplicação Phoenix (front-end + back-end) — ver ufvision/README.md
├── e2e/          Testes end-to-end (Playwright)
└── docs/         Proposta do projeto final (INF 321) e paleta de cores (PDF)
```

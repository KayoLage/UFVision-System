# UFVision System

Aplicação web da **UFVision**, equipe de competição de drones autônomos da Universidade Federal de Viçosa. O sistema divulga a equipe para o público externo e apoia a organização interna dos membros.

Projeto final da disciplina **INF 321 — Desenvolvimento de Sistemas Web** (UFV).

**Integrantes:** Kayo Lage, Thúlio Fernandes, Leonardo Scala e Matheus Souza.

## Funcionalidades (MVP)

**Público**
- Página inicial com apresentação da equipe e contato
- Sobre a UFVision: história, missão, visão, valores e linha do tempo
- Seção de apoio financeiro (doações via Pix — informativa, sem pagamento integrado)

**Área da equipe (após login)**
- Login com hierarquia de cargos (capitão, chefe de setor, membro)
- Bater ponto: registro de entrada e saída da sede, com resumo de horas
- Horas de sede: contribuição de cada membro por semana/mês (visão completa restrita a chefes e capitão)
- Justificativa de faltas em reuniões

Funcionalidades como quadro Kanban, marcação de reuniões, galeria e ponto por QR Code fazem parte da visão futura do produto e não estão no MVP.

## Tecnologias

- **Front-end:** HTML, CSS e JavaScript puro, sem frameworks (requisito da disciplina)
- **Back-end:** Elixir + Phoenix (planejado; ainda não implementado)

Nesta versão, login e dados da área da equipe são simulados no navegador com `localStorage`.

## Como executar

Não há build nem dependências. Basta servir a pasta do projeto com qualquer servidor estático:

```bash
python3 -m http.server 8000
```

Depois acesse `http://localhost:8000`.

### Contas de demonstração

Senha `123456` para todas:

| Cargo | E-mail |
|---|---|
| Capitão | `capitao@ufvision.com` |
| Chefe de setor | `software@ufvision.com` |
| Chefe de setor | `mecanica@ufvision.com` |
| Membro | `membro@ufvision.com` |

## Estrutura

```
├── index.html      Início
├── sobre.html      Sobre a UFVision
├── apoie.html      Apoie a equipe
├── login.html      Login
├── ponto.html      Bater ponto
├── horas.html      Horas de sede
├── faltas.html     Justificativa de faltas
├── css/            Estilos (paleta, componentes e páginas)
├── js/             Dados simulados, autenticação e lógica das páginas
├── assets/         Logo e imagens
└── docs/           Proposta do projeto e paleta de cores
```

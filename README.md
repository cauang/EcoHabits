# EcoHabits

[![CI](https://github.com/cauang/EcoHabits/actions/workflows/ci.yml/badge.svg)](https://github.com/cauang/EcoHabits/actions/workflows/ci.yml)

Aplicação web para criar hábitos sustentáveis, registrar um check-in por dia e acompanhar a própria evolução e a da comunidade. É um projeto universitário em equipe, feito com Elixir, Phoenix LiveView e PostgreSQL.

Há também um aplicativo móvel complementar: [EcoHabitsMobile](https://github.com/cauang/EcoHabitsMobile).

![Dashboard com pontos, sequência de dias e gráficos semanais (dados fictícios)](docs/dashboard.jpg)

## Funcionalidades

- **Conta:** cadastro e login com e-mail e senha, edição de nome e bio, troca de e-mail e senha com reautenticação.
- **Hábitos:** criação, edição, exclusão, busca por texto e filtro por categoria. Cada pessoa vê e altera apenas os seus.
- **Check-in diário:** um por hábito a cada dia, somando de 0 a 100 pontos, conforme o hábito.
- **Dashboard:** pontos totais, sequência de dias, pontos dos últimos 7 dias e das últimas 4 semanas, metas da semana e histórico.
- **Comunidade:** feed atualizado ao vivo, ranking de pontos e totais. De cada pessoa, só o nome aparece.

A estimativa de CO₂ usa um fator fixo de 3,4 kg por check-in. É um valor ilustrativo, não uma medição.

## Como executar

### Com Docker

Não é preciso ter Elixir instalado.

```bash
docker compose up --build
```

Acesse <http://localhost:4005>. O comando cria o banco, aplica as migrações e grava as categorias. Para apagar tudo, inclusive os dados, use `docker compose down -v`.

### Com Elixir

Requisitos: Elixir 1.15 ou mais recente (a CI usa 1.18 com OTP 27) e PostgreSQL em `localhost:5432` com usuário e senha `postgres`.

```bash
mix setup        # dependências, banco, categorias e assets
mix phx.server
```

Acesse <http://localhost:4000>. Os e-mails enviados em desenvolvimento ficam em <http://localhost:4000/dev/mailbox>.

Se preferir usar só o Postgres do Docker, suba-o com `docker compose up -d db` e informe o endereço:

```bash
export DATABASE_URL=ecto://postgres:postgres@localhost:55433/ecohabits_dev
mix setup
```

Para outras configurações, copie `.env.example` para `.env`.

## Testes

```bash
mix test         # cria e migra o banco de testes
mix precommit    # compilação sem avisos, formatação, Credo e testes
```

Se o Postgres não estiver em `localhost:5432`, defina `DB_HOST` e `DB_PORT`. A CI executa as mesmas verificações a cada push na `main` e em cada pull request.

## Arquitetura

```mermaid
flowchart LR
    N[Navegador] <-->|WebSocket| LV[LiveViews<br/>EcohabitsWeb]
    LV --> H[Ecohabits.Habitos<br/>hábitos, check-ins e pontos]
    LV --> A[Ecohabits.Accounts<br/>contas e sessões]
    H --> DB[(PostgreSQL)]
    A --> DB
    H -->|novo check-in| PS[Phoenix PubSub]
    PS -->|atualiza o feed| LV
```

| Caminho | Conteúdo |
| --- | --- |
| `lib/ecohabits/habitos.ex` | Regras de hábitos, check-ins, pontuação e feed |
| `lib/ecohabits/accounts.ex` | Contas, senhas e tokens |
| `lib/ecohabits/calendario.ex` | O que é "hoje" no horário dos usuários |
| `lib/ecohabits_web/live/` | Telas em LiveView |
| `priv/repo/migrations/` | Esquema do banco |

Algumas decisões:

- **Autorização no contexto.** As funções de `Habitos` que leem ou alteram hábitos recebem o escopo de quem está logado. Um id forjado no navegador resulta em "não encontrado".
- **Um check-in por dia garantido pelo banco.** Um índice único barra a repetição, mesmo em requisições simultâneas.
- **Dia no horário de Brasília.** Os horários são gravados em UTC, mas o dia vira à meia-noite local (`utc_offset_horas` em `config/config.exs`).

### Modelo de dados

```mermaid
erDiagram
    users ||--o{ users_tokens : possui
    users ||--o{ habitos : cria
    users ||--o{ registros_habitos : faz
    users ||--o{ pontuacoes_semanais : acumula
    categorias ||--o{ habitos : classifica
    habitos ||--o{ registros_habitos : recebe

    users {
        bigint id PK
        citext email UK
        string name
        string bio
        string hashed_password
        datetime confirmed_at
    }
    categorias {
        bigint id PK
        string nome UK
        text descricao
    }
    habitos {
        bigint id PK
        bigint usuario_id FK
        bigint categoria_id FK
        string nome
        text descricao
        int pontuacao
    }
    registros_habitos {
        bigint id PK
        bigint habito_id FK
        bigint usuario_id FK
        date data_realizacao
    }
    pontuacoes_semanais {
        bigint id PK
        bigint usuario_id FK
        date inicio_semana
        date fim_semana
        int total_pontos
    }
```

`registros_habitos` é único por hábito, usuário e data. `pontuacoes_semanais` é um resumo derivado dos check-ins. Os pontos são sempre calculados com a pontuação atual do hábito; editá-la muda também o valor dos check-ins antigos.

## Produção

O `Dockerfile` gera uma release que roda com um usuário sem privilégios. Variáveis obrigatórias: `SECRET_KEY_BASE`, `PHX_HOST` e o endereço do banco (`DATABASE_URL` ou `SUPABASE_DATABASE_URL`). As demais estão em `.env.example`.

```bash
/app/bin/migrate   # aplica as migrações
/app/bin/seed      # grava as categorias padrão que faltarem
/app/bin/server    # inicia o servidor
```

- **Banco já existente:** faça um backup e rode as migrações antes de publicar a nova versão. As tabelas atuais não são recriadas. Se houver check-ins ou e-mails repetidos, a migração para e mostra a consulta que os lista.
- **Supabase:** a conexão usa SSL com verificação do certificado. Baixe o certificado da autoridade no painel do projeto e informe o caminho em `DATABASE_SSL_CACERTFILE`.
- **E-mail:** sem `MAILGUN_API_KEY` e `MAILGUN_DOMAIN`, nenhum e-mail é enviado. O login funciona, mas a confirmação e a troca de e-mail não.

## Equipe

Projeto desenvolvido em equipe. A participação de cada pessoa está na [página de contribuidores](https://github.com/cauang/EcoHabits/graphs/contributors).

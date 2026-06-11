# Airbnb Chicago Analytics — pipeline SQL de ponta a ponta

Análise do mercado de aluguéis de curta duração de Chicago construída inteiramente em **PostgreSQL**: da carga bruta de 3,6 milhões de linhas até insights de negócio, com cada número rastreável à query que o produziu.

**Stack:** PostgreSQL 16 · Docker Compose · matplotlib (visuais)
**Fonte:** [Inside Airbnb](https://insideairbnb.com/), snapshot de 22/09/2025 — 8.660 anúncios, 3,16 mi de dias de calendário, 492 mil reviews.

## O que este projeto demonstra

Mais do que SQL sintaticamente correto, o projeto pratica disciplina de engenharia e análise: arquitetura em camadas (staging bruto → core tipado), limpeza com decisões documentadas e auditáveis (`core.cleaning_log`), EDA que vira filtro formal nas análises seguintes, e a regra editorial que governa tudo: **nenhum número em comentário ou neste README sem uma query que o reproduza**.

```
CSVs (data/) ──COPY──> staging (TEXT) ──regras──> core (tipado, PK/FK) ──> análises (05–08)
                                          │
                                          └──> core.cleaning_log (auditoria de cada descarte)
```

## Como reproduzir

Pré-requisitos: Docker Desktop e, para os gráficos, Python 3.10+.

```bash
# 0. Obter os dados (não versionados — ~400 MB descompactados)
#    Em https://insideairbnb.com/get-the-data → Chicago, baixe e descompacte
#    em data/: listings.csv, calendar.csv, reviews.csv, neighbourhoods.csv
#    (listings/calendar/reviews vêm como .csv.gz — use as versões detalhadas)

# 1. Configurar credenciais e subir o banco
cp .env.example .env          # edite a senha se desejar
docker compose up -d

# 2. Rodar o pipeline (idempotente — pode repetir do zero a qualquer momento)
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/01_schema.sql
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/02_load.sql
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/03_cleaning.sql

# 3. Análises (qualquer ordem)
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/04_eda.sql
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/05_ocupacao_receita.sql
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/06_sazonalidade.sql
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/07_licencas.sql
docker compose exec postgres psql -U airbnb -d airbnb_chicago --pset=pager=off -f /sql/08_superhosts.sql

# 4. (Opcional) Regenerar os gráficos a partir do banco
pip install psycopg2-binary matplotlib
python scripts/gera_graficos.py
```

Cada script de carga termina com um bloco de validação que compara contagens carregadas vs. esperadas e imprime `OK`/`DIVERGENTE` — o critério de aceite está embutido no próprio pipeline.

## Insights

### 1. Preço não é receita: o bairro mais caro é só o 5º em faturamento

O Near North Side tem a diária mediana mais alta da cidade ($234), mas ocupação de apenas 24% — e cai para 5º lugar em receita projetada. **Hyde Park entra no top-4 ($20.755/ano por anúncio) cobrando menos da metade, com 53% de ocupação.** Para quem investe, bairros de ocupação alta e preço moderado (Hyde Park, Lake View, Edgewater) entregam receita de bairro-vitrine com ticket de entrada menor.

![Receita por bairro](imagens/01_receita_por_bairro.png)
![Preço vs ocupação](imagens/03_preco_vs_ocupacao.png)

*Query: [`sql/05_ocupacao_receita.sql`](sql/05_ocupacao_receita.sql)*

### 2. A demanda projetada quase dobra entre inverno e verão

A indisponibilidade vai de ~25% em janeiro–fevereiro para 46,7% em julho–agosto: a alta temporada de Chicago é o verão, e a amplitude sazonal (~21 p.p.) supera em muito o efeito fim de semana (+2,9 p.p. de sexta/sábado sobre terça). Precificação dinâmica sazonal tem espaço claro; ajustes por dia da semana, bem menos.

![Sazonalidade](imagens/02_sazonalidade.png)

*Query: [`sql/06_sazonalidade.sql`](sql/06_sazonalidade.sql)*

### 3. 33% dos anúncios não têm licença — mas geram só 3,2% da atividade

O número-manchete engana. Cruzando o cadastro de licenças com reviews dos últimos 12 meses (proxy de estadias reais), a maior parte do estoque sem registro é **inativo**. E o % por bairro aponta o lugar errado: o Loop tem 57% dos anúncios sem licença mas só 1,4% de atividade irregular, enquanto o Near North Side combina 54% com o maior volume absoluto da cidade (701 reviews em 12 meses vindas de anúncios sem registro). Fiscalização orientada pela métrica óbvia visitaria os bairros errados.

![Licenças](imagens/04_licencas.png)

*Query: [`sql/07_licencas.sql`](sql/07_licencas.sql)*

### 4. O prêmio do superhost é composto — e está na consistência

Superhosts cobram +8,2% (mediana $159 vs $147) **e** ocupam +1,1 p.p., o que compõe +12,4% de receita projetada ($13.356 vs $11.886). No score, o p25 dos superhosts (4,82) supera a mediana dos demais (4,77). E a taxa de resposta revela o mecanismo: a mediana satura em 100% nos dois grupos, mas no p10 os demais caem a 87% enquanto superhosts seguram 98% — o diferencial não é responder rápido, é *nunca* deixar de responder. (Associação, não causalidade — ver limitações.)

![Superhosts](imagens/05_superhosts.png)

*Query: [`sql/08_superhosts.sql`](sql/08_superhosts.sql)*

## Limitações

Assumidas explicitamente — cada uma está documentada no arquivo SQL correspondente:

1. **Indisponível ≠ reservado.** O calendar não distingue reserva de bloqueio pelo anfitrião. A "ocupação estimada" é um teto da ocupação real, e a receita projetada herda o viés. Os números valem para comparação relativa entre bairros/segmentos, não como faturamento absoluto (`05`).
2. **Sem preço diário.** O snapshot traz `calendar.price` 100% nulo; receita usa o preço-anúncio como diária constante, e a sazonalidade medida é de demanda, não de preço (`05`, `06`).
3. **Viés de horizonte de reserva.** Meses próximos ao snapshot (out/2025) mostram indisponibilidade inflada porque calendários enchem no curto prazo (`06`).
4. **Snapshot único.** Uma fotografia de 22/09/2025; 2025 é ano parcial nas séries de reviews (`04`, `06`).
5. **Dados corrompidos na origem.** Hotel rooms com mediana de $40.000/noite foram excluídos das análises de preço (117 anúncios, 1,4% da base); outliers restantes são sinalizados, não removidos (`04`, `03`).
6. **Associação ≠ causalidade.** O selo superhost não comprovadamente *causa* receita maior; bons operadores tendem a obter o selo (`08`).

## Estrutura do repositório

```
├── docker-compose.yml        # Postgres 16 + bind mounts de ./data e ./sql
├── data/                     # CSVs do Inside Airbnb (não versionados)
├── sql/
│   ├── 01_schema.sql         # staging (TEXT) + core (tipado, PK/FK)
│   ├── 02_load.sql           # COPY server-side + validação de contagens
│   ├── 03_cleaning.sql       # staging → core, 7 regras documentadas + cleaning_log
│   ├── 04_eda.sql            # exploração; achados viram filtros F1–F6
│   ├── 05_ocupacao_receita.sql
│   ├── 06_sazonalidade.sql
│   ├── 07_licencas.sql
│   └── 08_superhosts.sql
├── imagens/                  # gráficos gerados a partir das queries
├── scripts/
│   └── gera_graficos.py      # regenera imagens/ consultando o banco
└── docs/
    └── dicionario_dados.md   # colunas, tipos e regras de limpeza
```

## Licenças

Código sob [licença MIT](LICENSE). Os dados são do [Inside Airbnb](https://insideairbnb.com/), disponibilizados sob [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) — crédito a Inside Airbnb pelo trabalho de coleta e publicação.

## Documentação

O [dicionário de dados](docs/dicionario_dados.md) detalha colunas, tipos e regras de limpeza. Decisões de qualidade de dados notáveis encontradas no caminho: sentinela INT32 (`2.147.483.647`) usado pela origem para "sem limite de noites"; `'N/A'` literal convivendo com vazios no mesmo campo; e os 19,4% de nulos em campos de review que coincidem exatamente com anúncios que nunca tiveram review — verificado por query, como tudo aqui.

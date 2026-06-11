# Dicionário de dados — Airbnb Chicago Analytics

Fonte: [Inside Airbnb](https://insideairbnb.com/), snapshot de **22/09/2025** para Chicago.
Arquitetura em duas camadas: **`staging`** (espelho 1:1 dos CSVs, tudo `TEXT`) e **`core`** (tipada, com PKs/FKs). Este dicionário documenta a camada `core` — a usada pelas análises — e as regras de limpeza aplicadas na transição (`sql/03_cleaning.sql`). Somente as colunas efetivamente usadas nas análises estão detalhadas; as demais existem em `core.listings` com a mesma convenção de limpeza.

## Regras gerais de limpeza (staging → core)

| # | Regra | Exemplo |
|---|-------|---------|
| 1 | Strings vazias e `'N/A'` viram `NULL` | `host_response_rate`: 618 vazios + 548 `N/A` → `NULL` |
| 2 | Preços: remoção de `$` e separador de milhar; **sem imputação** de nulos | `"$1,250.00"` → `1250.00`; 835 listings sem preço mantidos `NULL` |
| 3 | Booleanos `t`/`f` da origem → `BOOLEAN` nativo | `host_is_superhost` |
| 4 | Percentuais `'95%'` → `NUMERIC` | `host_response_rate` → `95.00` |
| 5 | Inteiros que chegam como decimal passam por `::NUMERIC::INTEGER` | `bedrooms = "1.0"` → `1` |
| 6 | Registros órfãos (FK quebrada) **descartados**, com contagem em `core.cleaning_log` | 1.095 linhas de calendar; 154 reviews |
| 7 | Outliers de preço **sinalizados** (`price_is_outlier`), nunca removidos | Regra de Tukey, 1,5×IQR |

## `core.listings` — 8.660 linhas

Uma linha por anúncio. PK: `id`.

| Coluna | Tipo | Limpeza/observação |
|--------|------|--------------------|
| `id` | `BIGINT` | PK. Referenciada por `calendar` e `reviews` |
| `host_id` | `BIGINT` | — |
| `host_since` | `DATE` | Vazio → `NULL` |
| `host_response_time` | `TEXT` | `''`/`'N/A'` → `NULL` (regra 1) |
| `host_response_rate` | `NUMERIC(5,2)` | `'95%'` → `95.00` (regras 1 e 4); 13,5% nulos |
| `host_acceptance_rate` | `NUMERIC(5,2)` | Idem; 12,1% nulos |
| `host_is_superhost` | `BOOLEAN` | `t`/`f` (regra 3); 3,3% nulos |
| `neighbourhood_cleansed` | `TEXT` | Bairro oficial (77 áreas comunitárias de Chicago) |
| `room_type` | `TEXT` | 4 valores; `Hotel room` excluído das análises de preço (preços corrompidos — `sql/04_eda.sql`, Bloco 4) |
| `accommodates` | `INTEGER` | Regra 5 |
| `bathrooms`, `bedrooms`, `beds` | `NUMERIC(4,1)` / `INTEGER` / `INTEGER` | 9,1% / 2,2% / 9,1% nulos |
| `price` | `NUMERIC(10,2)` | Diária em US$ (regra 2); 9,6% nulos, mantidos sem imputação |
| `minimum_nights`, `maximum_nights` | `INTEGER` | Origem usa 2.147.483.647 (INT32 máx.) como sentinela de "sem limite" |
| `minimum_nights_avg_ntm`, `maximum_nights_avg_ntm` | `NUMERIC(12,2)` | Dimensionado para a magnitude herdada do sentinela (máx. ~529,5 mi) |
| `has_availability` | `BOOLEAN` | Regra 3 |
| `availability_30/60/90/365` | `INTEGER` | Dias disponíveis nas janelas futuras |
| `number_of_reviews` | `INTEGER` | — |
| `number_of_reviews_ltm` | `INTEGER` | Reviews nos últimos 12 meses — proxy de atividade real (`sql/07_licencas.sql`) |
| `first_review`, `last_review` | `DATE` | Nulos (19,4%) coincidem exatamente com `number_of_reviews = 0` |
| `review_scores_rating` (e demais `review_scores_*`) | `NUMERIC(3,2)` | Escala 1–5; 19,4% nulos (listings sem review) |
| `license` | `TEXT` | Nº de registro STR ou `NULL` (33,2%); sem valores "Exempt" neste snapshot |
| `instant_bookable` | `BOOLEAN` | Regra 3 |
| `reviews_per_month` | `NUMERIC(6,2)` | — |
| `price_is_outlier` | `BOOLEAN` | **Derivada** em `03_cleaning.sql`: Tukey 1,5×IQR; 594 sinalizados (7,6%); `NULL` quando sem preço |

Colunas omitidas da origem: `neighbourhood_group_cleansed` (100% nula em Chicago).

## `core.calendar` — 3.160.900 linhas

Disponibilidade projetada, **365 dias por listing** (22/09/2025 a 23/09/2026, contíguos — verificado em `sql/04_eda.sql`, Bloco 1). PK composta: (`listing_id`, `date`). FK: `listing_id` → `listings.id` (1.095 órfãs descartadas).

| Coluna | Tipo | Limpeza/observação |
|--------|------|--------------------|
| `listing_id` | `BIGINT` | FK, `NOT NULL` |
| `date` | `DATE` | — |
| `available` | `BOOLEAN` | `t`/`f`; **`f` significa indisponível, não necessariamente reservado** (limitação central — `sql/05_ocupacao_receita.sql`) |
| `price`, `adjusted_price` | `NUMERIC(10,2)` | **100% nulos neste snapshot** (0 de 3.161.995) — Inside Airbnb não publica mais preço diário |
| `minimum_nights`, `maximum_nights` | `INTEGER` | Mesmo sentinela INT32 da origem |

## `core.reviews` — 492.311 linhas

Uma linha por review, 03/07/2009 a 23/09/2025. PK: `id`. FK: `listing_id` → `listings.id` (154 órfãs descartadas).

| Coluna | Tipo | Limpeza/observação |
|--------|------|--------------------|
| `id` | `BIGINT` | PK |
| `listing_id` | `BIGINT` | FK, `NOT NULL` |
| `date` | `DATE` | 2025 é ano parcial (até setembro) |
| `reviewer_id` | `BIGINT` | — |
| `reviewer_name`, `comments` | `TEXT` | Vazio → `NULL` |

## `core.neighbourhoods` — 77 linhas

As 77 áreas comunitárias oficiais de Chicago. PK: `neighbourhood`. Coluna `neighbourhood_group` da origem omitida (100% nula).

## `core.cleaning_log`

Tabela de auditoria gerada a cada execução de `03_cleaning.sql`: cada decisão de limpeza registra evento, quantidade e justificativa (`executado_em` com timestamp). Permite rastrear por que `staging` e `core` diferem em contagem.

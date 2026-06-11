-- =============================================================================
-- 04_eda.sql — Análise exploratória (EDA) sobre a camada core
-- =============================================================================
-- Cada bloco traz a pergunta, a query e o ACHADO observado nesta base
-- (snapshot Inside Airbnb de 22/09/2025). Os achados definem os filtros
-- das análises da Fase 3, consolidados no bloco final.
--
-- Execução:
--   docker compose exec postgres psql -U airbnb -d airbnb_chicago -f /sql/04_eda.sql
-- =============================================================================

-- =============================================================================
-- Bloco 1 — Volumetria geral
-- ACHADO: 8.660 listings, 3.160.900 linhas de calendar e 492.311 reviews.
-- 3.160.900 = 8.660 x 365: o calendar cobre exatamente 365 dias por listing,
-- sem buracos — não é necessário tratar janelas incompletas na Fase 3.
-- =============================================================================

SELECT 'listings'       AS tabela, count(*) AS linhas FROM core.listings        UNION ALL
SELECT 'calendar',               count(*)             FROM core.calendar        UNION ALL
SELECT 'reviews',                count(*)             FROM core.reviews         UNION ALL
SELECT 'neighbourhoods',         count(*)             FROM core.neighbourhoods
ORDER BY linhas DESC;

-- Confirmação 1: dias de calendário por listing (mín = máx = 365)
SELECT min(dias) AS dias_min, max(dias) AS dias_max, count(*) AS listings
FROM (SELECT listing_id, count(*) AS dias FROM core.calendar GROUP BY listing_id) d;

-- Confirmação 2: contiguidade — janela (fim - início + 1) igual ao nº de dias
-- significa nenhuma data faltante dentro da janela de cada listing.
-- RESULTADO: 8.660 contíguos, 0 com buracos.
SELECT count(*) FILTER (WHERE fim - inicio + 1 = dias)  AS listings_contiguos,
       count(*) FILTER (WHERE fim - inicio + 1 <> dias) AS listings_com_buracos
FROM (
    SELECT listing_id, min(date) AS inicio, max(date) AS fim, count(*) AS dias
    FROM core.calendar
    GROUP BY listing_id
) d;

-- =============================================================================
-- Bloco 2 — Percentual de nulos por coluna relevante
-- ACHADO (sobre 8.660 listings):
--   price                 9,6%  -> análises de preço perdem ~10% da base
--   review_scores_rating 19,4%  -> 1.684 listings nunca avaliados (sem review)
--   host_response_rate   13,5%  | host_acceptance_rate 12,1%
--   beds/bathrooms        9,1%  | bedrooms 2,2% | license 33,2%
-- first_review, reviews_per_month e review_scores_rating faltam JUNTOS
-- (1.684 listings, 19,4%) — verificado na segunda query: o grupo coincide
-- exatamente com number_of_reviews = 0. São listings sem nenhuma review,
-- não falhas independentes de coleta.
-- =============================================================================

SELECT col AS coluna,
       nulos,
       round(100.0 * nulos / total, 1) AS pct_nulos
FROM (
    SELECT count(*) AS total,
           count(*) FILTER (WHERE price                IS NULL) AS price,
           count(*) FILTER (WHERE bedrooms             IS NULL) AS bedrooms,
           count(*) FILTER (WHERE beds                 IS NULL) AS beds,
           count(*) FILTER (WHERE bathrooms            IS NULL) AS bathrooms,
           count(*) FILTER (WHERE host_response_rate   IS NULL) AS host_response_rate,
           count(*) FILTER (WHERE host_acceptance_rate IS NULL) AS host_acceptance_rate,
           count(*) FILTER (WHERE host_is_superhost    IS NULL) AS host_is_superhost,
           count(*) FILTER (WHERE review_scores_rating IS NULL) AS review_scores_rating,
           count(*) FILTER (WHERE reviews_per_month    IS NULL) AS reviews_per_month,
           count(*) FILTER (WHERE first_review         IS NULL) AS first_review,
           count(*) FILTER (WHERE license              IS NULL) AS license
    FROM core.listings
) t
CROSS JOIN LATERAL (
    VALUES ('price', price), ('bedrooms', bedrooms), ('beds', beds),
           ('bathrooms', bathrooms), ('host_response_rate', host_response_rate),
           ('host_acceptance_rate', host_acceptance_rate),
           ('host_is_superhost', host_is_superhost),
           ('review_scores_rating', review_scores_rating),
           ('reviews_per_month', reviews_per_month),
           ('first_review', first_review), ('license', license)
) v(col, nulos)
ORDER BY pct_nulos DESC;

-- Verificação da co-ocorrência: os dois números abaixo devem ser idênticos
-- (1.684) — todo listing sem review tem exatamente os mesmos campos nulos.
SELECT count(*) FILTER (WHERE number_of_reviews = 0) AS listings_sem_review,
       count(*) FILTER (WHERE number_of_reviews = 0
                          AND review_scores_rating IS NULL
                          AND first_review         IS NULL
                          AND reviews_per_month    IS NULL) AS sem_review_e_3_nulos
FROM core.listings;

-- =============================================================================
-- Bloco 3 — Distribuição de preço em percentis
-- ACHADO (7.825 listings com preço):
--   p1=29 | p25=97 | p50=153 | p75=240 | p90=398 | p95=588 | p99=3.105 | máx=50.032
-- A cauda direita é extrema: p99 é 20x a mediana. Cerca de 594 listings (7,6%)
-- caem fora da cerca de Tukey [Q1-1.5*IQR, Q3+1.5*IQR] = [-117,50; 454,50]
-- (flag price_is_outlier, calculada em 03_cleaning.sql).
-- =============================================================================

SELECT unnest(ARRAY['p1','p5','p25','p50 (mediana)','p75','p90','p95','p99','máx']) AS percentil,
       unnest(percentile_cont(ARRAY[0.01,0.05,0.25,0.50,0.75,0.90,0.95,0.99,1.0])
              WITHIN GROUP (ORDER BY price))::NUMERIC(10,2)                          AS preco
FROM core.listings
WHERE price IS NOT NULL;

-- Cercas de Tukey e contagem de outliers (mesma regra de 03_cleaning.sql)
WITH stats AS (
    SELECT percentile_cont(0.25) WITHIN GROUP (ORDER BY price) AS q1,
           percentile_cont(0.75) WITHIN GROUP (ORDER BY price) AS q3
    FROM core.listings
    WHERE price IS NOT NULL
)
SELECT s.q1::NUMERIC(10,2)                          AS q1,
       s.q3::NUMERIC(10,2)                          AS q3,
       (s.q1 - 1.5 * (s.q3 - s.q1))::NUMERIC(10,2)  AS cerca_inferior,
       (s.q3 + 1.5 * (s.q3 - s.q1))::NUMERIC(10,2)  AS cerca_superior,
       count(*) FILTER (WHERE l.price_is_outlier)   AS outliers,
       round(100.0 * count(*) FILTER (WHERE l.price_is_outlier) / count(*), 1) AS pct
FROM core.listings l
CROSS JOIN stats s
WHERE l.price IS NOT NULL
GROUP BY s.q1, s.q3;

-- =============================================================================
-- Bloco 4 — Preço por room_type
-- ACHADO: Entire home/apt domina (6.668 listings, 77% da base; mediana $177);
-- Private room: 1.839, mediana $60.
-- *** ANOMALIA: Hotel room tem mediana $40.000 (69 com preço) — preços
-- claramente corrompidos na origem.
-- A segunda query quantifica o impacto: excluir hotéis derruba o p99 de
-- $3.105 para $1.435. O máximo ($50.000) NÃO é hotel — é um listing comum
-- igualmente extremo, que permanece coberto pela flag price_is_outlier.
-- DECISÃO PARA A FASE 3: excluir room_type = 'Hotel room' das análises de
-- preço (117 listings, 1,4% da base; perda irrelevante, distorção enorme).
-- =============================================================================

SELECT room_type,
       count(*)                                            AS listings,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1)  AS pct_base,
       count(price)                                        AS com_preco,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY price)::NUMERIC(10,2) AS mediana,
       min(price)                                          AS minimo,
       max(price)                                          AS maximo
FROM core.listings
GROUP BY room_type
ORDER BY listings DESC;

-- Impacto da exclusão de hotéis na cauda da distribuição
SELECT cenario,
       n,
       p50,
       p99,
       maximo
FROM (
    SELECT 'com Hotel room' AS cenario,
           count(price) AS n,
           (percentile_cont(0.5)  WITHIN GROUP (ORDER BY price))::NUMERIC(10,2) AS p50,
           (percentile_cont(0.99) WITHIN GROUP (ORDER BY price))::NUMERIC(10,2) AS p99,
           max(price) AS maximo
    FROM core.listings WHERE price IS NOT NULL
    UNION ALL
    SELECT 'sem Hotel room',
           count(price),
           (percentile_cont(0.5)  WITHIN GROUP (ORDER BY price))::NUMERIC(10,2),
           (percentile_cont(0.99) WITHIN GROUP (ORDER BY price))::NUMERIC(10,2),
           max(price)
    FROM core.listings WHERE price IS NOT NULL AND room_type <> 'Hotel room'
) t;

-- =============================================================================
-- Bloco 5 — Preço por bairro (mediana, mínimo de 30 listings com preço,
--           já aplicando a exclusão de Hotel room definida no Bloco 4)
-- ACHADO: 76 bairros têm listings precificados; 43 têm n>=30 (amostra
-- confiável — primeira query).
-- Mais caros: Near North Side ($234, n=901), Loop ($223), Near South Side ($213).
-- Mais baratos: South Chicago ($31), New City ($32), Englewood ($43).
-- Gradiente centro-periferia nítido (~7x entre extremos).
-- DECISÃO PARA A FASE 3: rankings de bairro usam corte n>=30 e mediana
-- (não média), dada a cauda do Bloco 3.
-- =============================================================================

-- Quantos bairros existem e quantos superam o corte amostral
SELECT count(*)                       AS bairros_com_preco,
       count(*) FILTER (WHERE n >= 30) AS bairros_n30
FROM (
    SELECT neighbourhood_cleansed, count(price) AS n
    FROM core.listings
    WHERE price IS NOT NULL AND room_type <> 'Hotel room'
    GROUP BY neighbourhood_cleansed
) b;

SELECT neighbourhood_cleansed                                            AS bairro,
       count(price)                                                      AS listings_com_preco,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY price)::NUMERIC(10,2) AS mediana
FROM core.listings
WHERE price IS NOT NULL
  AND room_type <> 'Hotel room'          -- decisão do Bloco 4
GROUP BY neighbourhood_cleansed
HAVING count(price) >= 30
ORDER BY mediana DESC;

-- =============================================================================
-- Bloco 6 — Cobertura temporal das reviews
-- ACHADO: 492.311 reviews de 2009-07-03 a 2025-09-23 (16 anos).
-- Crescimento consistente pós-pandemia: 2022=62k, 2023=78k, 2024=102k;
-- 2025 tem 91k até setembro (ano parcial — não comparar com anos fechados).
-- DECISÃO PARA A FASE 3: séries anuais até 2024; 2025 tratado como parcial.
-- =============================================================================

SELECT min(date) AS primeira_review, max(date) AS ultima_review, count(*) AS total
FROM core.reviews;

SELECT extract(year FROM date)::INT AS ano, count(*) AS reviews
FROM core.reviews
GROUP BY 1
ORDER BY 1;

-- =============================================================================
-- Bloco 7 — Cobertura e disponibilidade do calendar
-- ACHADO: janela futura de 2025-09-22 a 2026-09-23 (snapshot + 365 dias).
-- O calendar é PROJEÇÃO de disponibilidade/preço, não histórico de ocupação.
-- 63,0% dos dias-listing estão disponíveis (1.991.447 de 3.160.900).
-- DECISÃO PARA A FASE 3: análises de "ocupação" usam disponibilidade
-- projetada como proxy, com essa limitação documentada.
-- =============================================================================

SELECT min(date)                                   AS inicio,
       max(date)                                   AS fim,
       count(*)                                    AS dias_listing,
       count(*) FILTER (WHERE available)           AS disponiveis,
       round(100.0 * count(*) FILTER (WHERE available) / count(*), 1) AS pct_disponivel
FROM core.calendar;

-- =============================================================================
-- SÍNTESE — Filtros definidos para a Fase 3 (derivados dos achados acima)
-- =============================================================================
--   F1. Análises de preço: price IS NOT NULL (exclui 9,6% — Bloco 2)
--   F2. Análises de preço: room_type <> 'Hotel room' (anomalia — Bloco 4)
--   F3. Tendência central de preço: mediana/percentis, nunca média (Bloco 3);
--       price_is_outlier disponível para análises de sensibilidade
--   F4. Rankings por bairro: mínimo de 30 listings com preço (Bloco 5)
--   F5. Séries temporais de reviews: anos fechados até 2024 (Bloco 6)
--   F6. Calendar = projeção 12 meses à frente, não ocupação realizada (Bloco 7)
-- =============================================================================

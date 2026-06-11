-- =============================================================================
-- 05_ocupacao_receita.sql — Taxa de ocupação estimada e receita projetada
-- =============================================================================
-- Metodologia:
--   * Ocupação estimada = dias indisponíveis / 365 (calendar cobre exatamente
--     365 dias por listing — verificado em 04_eda.sql, Bloco 1).
--   * Receita projetada = listings.price x dias indisponíveis. O calendar
--     deste snapshot NÃO traz preço diário (0 de 3.161.995 linhas preenchidas
--     — verificação no Bloco 0), portanto usa-se o preço-anúncio como diária.
--   * Filtros herdados da EDA (04_eda.sql): price IS NOT NULL nas métricas de
--     receita (F1); room_type <> 'Hotel room' (F2); bairros com n>=30 (F4);
--     medianas, não médias (F3).
--
-- *** LIMITAÇÃO OBRIGATÓRIA: indisponível ≠ reservado. Um dia indisponível
-- pode ser reserva real OU bloqueio do anfitrião (uso próprio, manutenção,
-- calendário fechado). A "ocupação" é, portanto, um TETO da ocupação real, e
-- a receita projetada herda o mesmo viés para cima. Os números valem para
-- comparação RELATIVA entre bairros/segmentos, não como receita absoluta.
-- =============================================================================

-- Bloco 0 — Verificação da premissa: calendar não tem preço diário
SELECT count(*) AS linhas_calendar, count(price) AS com_preco_diario
FROM core.calendar;

-- =============================================================================
-- Bloco 1 — Ocupação e receita por room_type
-- ACHADO: Private room tem a maior ocupação mediana (32,3%), mas receita
-- projetada de só $6.480/ano; Entire home/apt ocupa menos (28,5%) e rende
-- 2,5x mais ($16.214/ano, n=6.668 — 77% da base). Shared room ($2.398) é
-- nicho estatístico (n=36). Ocupação e receita NÃO andam juntas: a diária
-- ~3x maior do imóvel inteiro compensa a ocupação menor.
-- =============================================================================

WITH ocupacao_listing AS (
    SELECT c.listing_id,
           count(*) FILTER (WHERE NOT c.available)          AS dias_indisponiveis,
           count(*) FILTER (WHERE NOT c.available) / 365.0  AS taxa_ocupacao
    FROM core.calendar c
    GROUP BY c.listing_id
)
SELECT l.room_type,
       count(*)                                                       AS listings,
       round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY o.taxa_ocupacao)::NUMERIC, 1)
                                                                      AS ocupacao_mediana_pct,
       percentile_cont(0.5) WITHIN GROUP
           (ORDER BY l.price * o.dias_indisponiveis)::NUMERIC(12,0)   AS receita_proj_mediana
FROM core.listings l
JOIN ocupacao_listing o ON o.listing_id = l.id
WHERE l.room_type <> 'Hotel room'                       -- F2
GROUP BY l.room_type
ORDER BY receita_proj_mediana DESC NULLS LAST;

-- =============================================================================
-- Bloco 2 — Ocupação e receita por bairro (n>=30 listings com preço)
-- ACHADO: o ranking de receita NÃO é o ranking de preço (04_eda, Bloco 5).
--   1º Loop ($22.885/ano, occ 33,7%)  2º Lincoln Park ($21.760)
--   3º Lake View ($21.296, occ 45,2%) 4º Hyde Park ($20.755, occ 53,2%!)
-- Near North Side, o bairro de preço mais alto ($234 mediana), cai para 5º
-- em receita: ocupação de só 24,0% corrói a diária premium.
-- Hyde Park e Lake View entram no top-4 pela OCUPAÇÃO, não pelo preço —
-- maiores ocupações entre n>=30: South Chicago 58,5%, Hyde Park 53,2%,
-- Lower West Side 52,3%.
-- Caudas: Englewood ($2.257) e Kenwood ($2.925) combinam preço E ocupação
-- baixos (~12%).
-- =============================================================================

WITH ocupacao_listing AS (
    SELECT c.listing_id,
           count(*) FILTER (WHERE NOT c.available)          AS dias_indisponiveis,
           count(*) FILTER (WHERE NOT c.available) / 365.0  AS taxa_ocupacao
    FROM core.calendar c
    GROUP BY c.listing_id
),
por_bairro AS (
    SELECT l.neighbourhood_cleansed                                       AS bairro,
           count(l.price)                                                 AS listings_com_preco,
           round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY o.taxa_ocupacao)::NUMERIC, 1)
                                                                          AS ocupacao_mediana_pct,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY l.price) FILTER (WHERE l.price IS NOT NULL)::NUMERIC(10,0)
                                                                          AS preco_mediano,
           percentile_cont(0.5) WITHIN GROUP
               (ORDER BY l.price * o.dias_indisponiveis)
               FILTER (WHERE l.price IS NOT NULL)::NUMERIC(12,0)          AS receita_proj_mediana
    FROM core.listings l
    JOIN ocupacao_listing o ON o.listing_id = l.id
    WHERE l.room_type <> 'Hotel room'                   -- F2
    GROUP BY l.neighbourhood_cleansed
    HAVING count(l.price) >= 30                         -- F4
)
SELECT rank() OVER (ORDER BY receita_proj_mediana DESC) AS rank_receita,
       rank() OVER (ORDER BY preco_mediano DESC)        AS rank_preco,
       rank() OVER (ORDER BY ocupacao_mediana_pct DESC) AS rank_ocupacao,
       bairro,
       listings_com_preco,
       preco_mediano,
       ocupacao_mediana_pct,
       receita_proj_mediana
FROM por_bairro
ORDER BY rank_receita;

-- =============================================================================
-- INSIGHTS
-- 1. Receita é função de preço x ocupação, e os dois se compensam: o bairro
--    mais caro (Near North Side, $234) é só o 5º em receita (occ 24,0%),
--    enquanto Hyde Park chega ao 4º lugar ($20.755) com preço mediano bem
--    menor e ocupação de 53,2% — comparar rank_preco vs rank_receita na
--    saída do Bloco 2 evidencia essas inversões.
-- 2. Para investidores, bairros de ocupação alta e preço moderado (Hyde Park,
--    Lake View, Edgewater) entregam receita comparável aos bairros-vitrine
--    do centro, com ticket de entrada menor.
-- 3. Private rooms ocupam mais (32,3%) e rendem menos ($6.480): volume não
--    compensa diária baixa.
-- 4. Todos os valores são TETO (indisponível ≠ reservado) e valem para
--    comparação relativa — ver limitação no cabeçalho.
-- =============================================================================

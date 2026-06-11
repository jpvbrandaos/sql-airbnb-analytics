-- =============================================================================
-- 08_superhosts.sql — Superhosts vs. demais anfitriões
-- =============================================================================
-- Compara os dois grupos em preço, ocupação estimada, receita projetada e
-- scores. Filtros herdados: sem Hotel room (F2), medianas (F3); ocupação e
-- receita com a limitação do 05 (indisponível ≠ reservado).
-- Excluídos os 289 listings com host_is_superhost NULL (3,3% — hosts sem
-- dado, medidos em 04_eda.sql, Bloco 2).
-- =============================================================================

-- =============================================================================
-- Bloco 1 — Painel comparativo
-- ACHADO (medianas; superhosts n=3.872 vs demais n=4.382 listings; preço e
-- receita calculados sobre o subconjunto com preço: 3.585 vs 3.900):
--                       superhost   demais     delta
--   preço/noite            $159      $147      +8,2%
--   ocupação estimada      29,6%     28,5%     +1,1 p.p.
--   receita projetada    $13.356   $11.886     +12,4%
--   score geral             4,91      4,77     +0,14
--   taxa de resposta        100%      100%     empate (mediana saturada)
-- Superhosts cobram ~8% mais E ocupam um pouco mais — a vantagem composta
-- aparece na receita (+12,4%). O selo funciona como sinal de qualidade que
-- sustenta preço sem sacrificar demanda.
-- =============================================================================

WITH ocupacao_listing AS (
    SELECT listing_id,
           count(*) FILTER (WHERE NOT available)         AS dias_indisponiveis,
           count(*) FILTER (WHERE NOT available) / 365.0 AS taxa_ocupacao
    FROM core.calendar
    GROUP BY listing_id
)
SELECT CASE WHEN l.host_is_superhost THEN 'superhost' ELSE 'demais' END AS grupo,
       count(*)                                                          AS listings,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY l.price)
           FILTER (WHERE l.price IS NOT NULL)::NUMERIC(10,0)             AS preco_mediano,
       round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY o.taxa_ocupacao)::NUMERIC, 1)
                                                                         AS ocupacao_mediana_pct,
       percentile_cont(0.5) WITHIN GROUP
           (ORDER BY l.price * o.dias_indisponiveis)
           FILTER (WHERE l.price IS NOT NULL)::NUMERIC(12,0)             AS receita_proj_mediana,
       percentile_cont(0.5) WITHIN GROUP
           (ORDER BY l.review_scores_rating)
           FILTER (WHERE l.review_scores_rating IS NOT NULL)::NUMERIC(3,2)
                                                                         AS score_mediano,
       percentile_cont(0.5) WITHIN GROUP
           (ORDER BY l.host_response_rate)
           FILTER (WHERE l.host_response_rate IS NOT NULL)::NUMERIC(5,0) AS resposta_mediana_pct
FROM core.listings l
JOIN ocupacao_listing o ON o.listing_id = l.id
WHERE l.room_type <> 'Hotel room'          -- F2
  AND l.host_is_superhost IS NOT NULL
GROUP BY 1
ORDER BY 1 DESC;

-- =============================================================================
-- Bloco 2 — A diferença de score é maior do que parece
-- Em escala 1-5 comprimida no topo, +0,14 de mediana é muito: a distribuição
-- abaixo mostra os percentis de score por grupo.
-- ACHADO: superhost p25/p50/p75 = 4,82/4,91/4,98 vs demais 4,57/4,77/4,96.
-- O p25 dos superhosts (4,82) supera a MEDIANA dos demais (4,77), e o p25
-- dos demais (4,57) revela uma cauda de experiências ruins que praticamente
-- não existe entre superhosts.
-- =============================================================================

SELECT CASE WHEN host_is_superhost THEN 'superhost' ELSE 'demais' END AS grupo,
       (percentile_cont(ARRAY[0.25, 0.5, 0.75])
            WITHIN GROUP (ORDER BY review_scores_rating))::NUMERIC(3,2)[]
                                                                       AS score_p25_p50_p75
FROM core.listings
WHERE room_type <> 'Hotel room'
  AND host_is_superhost IS NOT NULL
  AND review_scores_rating IS NOT NULL
GROUP BY 1
ORDER BY 1 DESC;

-- =============================================================================
-- Bloco 3 — Taxa de resposta: a mediana satura, a cauda discrimina
-- A mediana de 100% nos dois grupos (Bloco 1) sugere empate, mas é artefato
-- de saturação da métrica. Descendo aos percentis inferiores:
-- ACHADO: p10/p25/p50 — superhosts 98/100/100 vs demais 87/99/100.
-- O p10 dos demais (87%) revela uma cauda de anfitriões pouco responsivos
-- que praticamente não existe entre superhosts (98%) — coerente com o
-- critério do programa, que exige taxa de resposta >= 90%.
-- =============================================================================

SELECT CASE WHEN host_is_superhost THEN 'superhost' ELSE 'demais' END AS grupo,
       count(host_response_rate)                                       AS com_taxa,
       (percentile_cont(ARRAY[0.10, 0.25, 0.50])
            WITHIN GROUP (ORDER BY host_response_rate))::NUMERIC(5,0)[]
                                                                       AS resposta_p10_p25_p50
FROM core.listings
WHERE room_type <> 'Hotel room'
  AND host_is_superhost IS NOT NULL
  AND host_response_rate IS NOT NULL
GROUP BY 1
ORDER BY 1 DESC;

-- =============================================================================
-- INSIGHTS
-- 1. O prêmio do superhost é real e composto: +8,2% no preço mediano E +1,1
--    p.p. de ocupação resultam em +12,4% de receita projetada mediana
--    ($13.356 vs $11.886).
-- 2. Score: +0,14 de mediana (4,91 vs 4,77) numa escala saturada no topo —
--    o p25 dos superhosts supera a mediana dos demais (Bloco 2).
-- 3. Taxa de resposta mediana é 100% nos dois grupos — neste mercado,
--    responder rápido é higiene, não diferencial.
-- 4. A mediana saturada, porém, esconde a cauda: no p10, demais caem a 87%
--    enquanto superhosts seguram 98% (Bloco 3). O diferencial não está em
--    responder rápido, mas em NUNCA deixar de responder.
-- 5. Nota causal honesta: o selo não necessariamente CAUSA a receita maior;
--    bons operadores tendem a obter o selo. O dado mostra associação.
-- =============================================================================

-- =============================================================================
-- 07_licencas.sql — Conformidade de registro STR (short-term rental)
-- =============================================================================
-- Chicago exige registro de aluguéis de curta duração. Neste snapshot o campo
-- license é binário na prática: ou traz um nº de registro (ex.: R23000108832)
-- ou é NULL — não há valores "Exempt" (verificação no Bloco 0).
--
-- A pergunta-chave não é só "% sem licença", mas "quanta ATIVIDADE REAL
-- acontece sem registro" — medida por number_of_reviews_ltm (reviews nos
-- últimos 12 meses), proxy de estadias efetivas. Um anúncio sem licença e
-- sem reviews pode ser apenas inativo; sem licença E com reviews recentes é
-- operação efetiva fora do registro.
-- =============================================================================

-- Bloco 0 — Verificação: license é nº de registro ou NULL (sem "Exempt")
-- ACHADO: 5.781 com registro, 2.879 NULL, 0 contendo 'exempt'.
SELECT count(*) FILTER (WHERE license IS NOT NULL)            AS com_registro,
       count(*) FILTER (WHERE license IS NULL)                AS sem_registro,
       count(*) FILTER (WHERE license ILIKE '%exempt%')       AS exempt
FROM core.listings;

-- =============================================================================
-- Bloco 1 — Panorama geral: % sem licença vs % da atividade real
-- ACHADO: 33,2% dos anúncios (2.879) não têm registro, MAS respondem por
-- apenas 3,2% das reviews dos últimos 12 meses (3.871 de 119.632).
-- Destes 2.879, só 892 tiveram alguma review no período.
-- Leitura: a maior parte dos sem-licença é estoque INATIVO (anúncios
-- dormentes), não operação clandestina em escala.
-- =============================================================================

SELECT count(*)                                                          AS listings,
       count(*) FILTER (WHERE license IS NULL)                           AS sem_licenca,
       round(100.0 * count(*) FILTER (WHERE license IS NULL) / count(*), 1)
                                                                         AS pct_sem_licenca,
       count(*) FILTER (WHERE license IS NULL AND number_of_reviews_ltm > 0)
                                                                         AS sem_licenca_ativos,
       sum(number_of_reviews_ltm)                                        AS reviews_ltm_total,
       sum(number_of_reviews_ltm) FILTER (WHERE license IS NULL)         AS reviews_ltm_sem_licenca,
       round(100.0 * sum(number_of_reviews_ltm) FILTER (WHERE license IS NULL)
             / sum(number_of_reviews_ltm), 1)                            AS pct_atividade_sem_licenca
FROM core.listings;

-- =============================================================================
-- Bloco 2 — Por bairro (n>=30): % sem licença x % da atividade sem licença
-- ACHADO: os campeões de % sem licença contam duas histórias diferentes:
--   South Chicago    66,7% sem licença | 10,8% da atividade local sem registro
--   Loop             57,3%             |  1,4%  <- quase tudo estoque inativo
--   Near North Side  54,5%             |  6,1% (701 reviews_ltm — o MAIOR
--                                              volume absoluto da cidade)
-- O Loop tem mais da metade dos anúncios sem registro, mas a atividade real
-- deles é desprezível; já o Near North Side combina % alto COM volume — é
-- onde a fiscalização teria mais efeito por anúncio visitado.
-- Mais conformes (n>=30): Lincoln Square (13,0%), Jefferson Park (13,2%),
-- Brighton Park (15,2%).
-- =============================================================================

WITH por_bairro AS (
    SELECT neighbourhood_cleansed                                        AS bairro,
           count(*)                                                      AS listings,
           count(*) FILTER (WHERE license IS NULL)                       AS sem_licenca,
           count(*) FILTER (WHERE license IS NULL
                              AND number_of_reviews_ltm > 0)             AS sem_licenca_ativos,
           sum(number_of_reviews_ltm)                                    AS reviews_ltm,
           sum(number_of_reviews_ltm) FILTER (WHERE license IS NULL)     AS reviews_ltm_sem_lic
    FROM core.listings
    GROUP BY neighbourhood_cleansed
    HAVING count(*) >= 30                                -- F4 (aqui sobre o total)
)
SELECT rank() OVER (ORDER BY 1.0 * sem_licenca / listings DESC)  AS rank_pct_sem_lic,
       bairro,
       listings,
       sem_licenca,
       round(100.0 * sem_licenca / listings, 1)                  AS pct_sem_licenca,
       sem_licenca_ativos,
       reviews_ltm_sem_lic,
       round(100.0 * reviews_ltm_sem_lic / nullif(reviews_ltm, 0), 1)
                                                                 AS pct_atividade_sem_lic
FROM por_bairro
ORDER BY rank_pct_sem_lic;

-- =============================================================================
-- Bloco 3 — Onde está a operação ativa sem registro (volume absoluto)
-- ACHADO: ranking por reviews_ltm de anúncios sem licença concentra o
-- problema em poucos bairros centrais — Near North Side (701) lidera com
-- folga. % alto sem volume (South Chicago, 12 reviews) é ruído estatístico
-- de base pequena; volume absoluto é o que orienta enforcement.
-- =============================================================================

SELECT neighbourhood_cleansed                                            AS bairro,
       count(*) FILTER (WHERE license IS NULL
                          AND number_of_reviews_ltm > 0)                 AS anuncios_ativos_sem_lic,
       sum(number_of_reviews_ltm) FILTER (WHERE license IS NULL)         AS reviews_ltm_sem_lic
FROM core.listings
GROUP BY neighbourhood_cleansed
HAVING sum(number_of_reviews_ltm) FILTER (WHERE license IS NULL) > 0
ORDER BY reviews_ltm_sem_lic DESC
LIMIT 15;

-- =============================================================================
-- INSIGHTS
-- 1. O número-manchete (33,2% sem licença) engana: só 3,2% da atividade real
--    (reviews 12m) vem de anúncios sem registro. O grosso do estoque sem
--    licença está dormente — anúncios sem reservas recentes.
-- 2. % sem licença e atividade sem licença apontam para lugares diferentes:
--    o Loop tem 57,3% sem registro mas 1,4% de atividade irregular; o Near
--    North Side combina 54,5% com o maior volume absoluto (701 reviews_ltm).
--    Política pública orientada por % visitaria os bairros errados.
-- 3. Para o portfólio: este cruzamento (cadastro x atividade real) é o tipo
--    de análise que muda decisão — a métrica óbvia e a métrica útil
--    divergem, e a query do Bloco 3 mostra onde agir.
-- =============================================================================

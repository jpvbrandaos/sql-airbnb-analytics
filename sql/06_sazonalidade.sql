-- =============================================================================
-- 06_sazonalidade.sql — Sazonalidade de demanda por mês e dia da semana
-- =============================================================================
-- O plano original incluía preço médio por mês, mas o calendar deste snapshot
-- não publica preço diário (0 linhas preenchidas — verificado em
-- 05_ocupacao_receita.sql, Bloco 0). A sazonalidade aqui é de DEMANDA,
-- medida por indisponibilidade (proxy de ocupação, com a mesma limitação
-- documentada no 05: indisponível ≠ reservado).
--
-- *** VIÉS DE HORIZONTE DE RESERVA: o snapshot é de 22/09/2025. Meses
-- próximos ao snapshot mostram indisponibilidade alta em parte porque
-- calendários enchem no curto prazo (reservas já feitas); meses distantes
-- ainda receberão reservas. Comparações limpas: entre meses distantes entre
-- si, ou contra o mesmo deslocamento temporal.
-- =============================================================================

-- =============================================================================
-- Bloco 1 — Indisponibilidade por mês
-- ACHADO (% dias indisponíveis):
--   2025: set 63,2* | out 49,7 | nov 32,2 | dez 26,3
--   2026: jan 25,6 | fev 25,2 | mar 29,0 | abr 35,2 | mai 35,6
--         jun 39,7 | jul 46,7 | ago 46,7 | set 47,2*   (*meses parciais)
-- Lido com o viés de horizonte em mente: out/2025 (49,7%) está inflado por
-- proximidade do snapshot. O sinal limpo é a RAMPA de jan (25,6%) a jul/ago
-- (46,7%): alta temporada de Chicago é o VERÃO, com demanda quase dobrando
-- sobre o inverno. Jan-fev são o vale (≈25%) — consistente com invernos
-- rigorosos da cidade.
-- =============================================================================

SELECT to_char(date_trunc('month', date), 'YYYY-MM')                  AS mes,
       count(*)                                                        AS dias_listing,
       round(100.0 * count(*) FILTER (WHERE NOT available) / count(*), 1)
                                                                       AS pct_indisponivel,
       CASE WHEN count(DISTINCT date) < extract(day FROM
                 (date_trunc('month', min(date)) + INTERVAL '1 month - 1 day')::date)::INT
            THEN 'parcial' ELSE 'completo' END                         AS cobertura
FROM core.calendar
GROUP BY date_trunc('month', date)
ORDER BY date_trunc('month', date);

-- =============================================================================
-- Bloco 2 — Indisponibilidade por dia da semana
-- ACHADO: sexta (38,4%) e sábado (38,6%) lideram; terça é o piso (35,7%).
-- A amplitude é modesta (~3 p.p.): o mercado de Chicago é menos "fim de
-- semana" do que se esperaria. Hipótese consistente com o minimum_nights
-- mediano de 2 noites (e p75 = 32 — cauda de aluguel mensal), que dilui o
-- pico de sex/sáb pelos dias vizinhos — query de apoio abaixo.
-- =============================================================================

-- Apoio: distribuição de minimum_nights (mediana 2; p75 = 32 noites)
SELECT percentile_cont(ARRAY[0.25, 0.5, 0.75])
           WITHIN GROUP (ORDER BY minimum_nights) AS p25_p50_p75
FROM core.listings
WHERE minimum_nights IS NOT NULL AND room_type <> 'Hotel room';

SELECT extract(isodow FROM date)::INT                                  AS dow,
       to_char(date, 'TMDay')                                          AS dia_semana,
       round(100.0 * count(*) FILTER (WHERE NOT available) / count(*), 1)
                                                                       AS pct_indisponivel
FROM core.calendar
GROUP BY 1, 2
ORDER BY 1;

-- =============================================================================
-- INSIGHTS
-- 1. Alta temporada = verão (jul-ago, 46,7% de indisponibilidade), vale =
--    inverno (jan-fev, ~25%): a demanda projetada quase dobra entre as
--    estações. Precificação dinâmica sazonal tem espaço claro em Chicago.
-- 2. O efeito fim de semana existe mas é pequeno (sex/sáb +2,9 p.p. sobre
--    terça) — ajustes de preço por dia da semana renderiam menos que os
--    sazonais.
-- 3. Honestidade metodológica: sem preço diário no calendar, esta análise
--    captura sazonalidade de DEMANDA, não de preço; e meses próximos ao
--    snapshot carregam viés de horizonte de reserva (out/2025 inflado).
-- =============================================================================

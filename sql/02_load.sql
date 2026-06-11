-- =============================================================================
-- 02_load.sql — Carga dos CSVs do Inside Airbnb para a camada staging
-- =============================================================================
-- COPY server-side: o PostgreSQL lê diretamente de /data, que é o bind mount
-- (somente leitura) da pasta ./data do projeto dentro do container.
--
-- Re-executável: TRUNCATE antes de cada COPY evita duplicação em re-cargas.
--
-- Contagens esperadas (medidas na origem com parser CSV, ignorando cabeçalho):
--   listings        8.660
--   calendar    3.161.995
--   reviews       492.465
--   neighbourhoods     77
--
-- Execução:
--   docker compose exec postgres psql -U airbnb -d airbnb_chicago -f /sql/02_load.sql
-- =============================================================================


TRUNCATE staging.neighbourhoods, staging.listings, staging.calendar, staging.reviews;

COPY staging.neighbourhoods FROM '/data/neighbourhoods.csv' WITH (FORMAT csv, HEADER true);
COPY staging.listings       FROM '/data/listings.csv'       WITH (FORMAT csv, HEADER true);
COPY staging.calendar       FROM '/data/calendar.csv'       WITH (FORMAT csv, HEADER true);
COPY staging.reviews        FROM '/data/reviews.csv'        WITH (FORMAT csv, HEADER true);

-- =============================================================================
-- Verificação: contagem carregada vs. esperada
-- =============================================================================

WITH esperado (tabela, linhas_esperadas) AS (
    VALUES ('neighbourhoods',      77),
           ('listings',          8660),
           ('reviews',         492465),
           ('calendar',       3161995)
),
carregado (tabela, linhas_carregadas) AS (
    SELECT 'neighbourhoods', count(*) FROM staging.neighbourhoods UNION ALL
    SELECT 'listings',       count(*) FROM staging.listings       UNION ALL
    SELECT 'reviews',        count(*) FROM staging.reviews        UNION ALL
    SELECT 'calendar',       count(*) FROM staging.calendar
)
SELECT e.tabela,
       e.linhas_esperadas,
       c.linhas_carregadas,
       CASE WHEN e.linhas_esperadas = c.linhas_carregadas
            THEN 'OK' ELSE 'DIVERGENTE' END AS status
FROM esperado e
JOIN carregado c USING (tabela)
ORDER BY e.linhas_esperadas;

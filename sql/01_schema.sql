-- =============================================================================
-- 01_schema.sql — Airbnb Chicago Analytics
-- =============================================================================
-- Define a arquitetura de dados em duas camadas (padrão ELT):
--
--   staging  Camada bruta. Espelho 1:1 dos CSVs do Inside Airbnb, todas as
--            colunas em TEXT. Decisão deliberada: o COPY do PostgreSQL é
--            atômico — um único valor fora do tipo (ex.: price = "$1,250.00",
--            taxas como "95%", booleanos como "t"/"f") abortaria a carga
--            inteira. Aterrissando como texto, nenhuma linha é perdida e
--            toda conversão de tipo acontece em SQL versionado, não em
--            edição manual do arquivo de origem.
--
--   core     Camada tipada e íntegra. Tipos semânticos (DATE, NUMERIC,
--            BOOLEAN, BIGINT), chaves primárias e estrangeiras. As regras
--            de conversão staging -> core vivem no script de transformação
--            (etapa posterior à carga), tornando a
--            limpeza dos dados explícita, auditável e reprodutível.
--
-- Re-executável: DROP ... CASCADE no topo permite reconstruir do zero.
--
-- Execução:
--   docker compose exec postgres psql -U airbnb -d airbnb_chicago -f /sql/01_schema.sql
-- =============================================================================

DROP SCHEMA IF EXISTS staging CASCADE;
DROP SCHEMA IF EXISTS core CASCADE;

CREATE SCHEMA staging;
CREATE SCHEMA core;

COMMENT ON SCHEMA staging IS 'Camada bruta: espelho dos CSVs, tudo TEXT, sem constraints.';
COMMENT ON SCHEMA core    IS 'Camada tipada: tipos semânticos, PKs e FKs. Fonte para análises.';

-- =============================================================================
-- STAGING — espelho fiel dos CSVs (carga via COPY em 02_load.sql)
-- Colunas na ordem exata dos cabeçalhos dos arquivos.
-- =============================================================================

CREATE TABLE staging.neighbourhoods (
    neighbourhood_group TEXT,
    neighbourhood       TEXT
);

CREATE TABLE staging.calendar (
    listing_id      TEXT,
    date            TEXT,
    available       TEXT,
    price           TEXT,
    adjusted_price  TEXT,
    minimum_nights  TEXT,
    maximum_nights  TEXT
);

CREATE TABLE staging.reviews (
    listing_id    TEXT,
    id            TEXT,
    date          TEXT,
    reviewer_id   TEXT,
    reviewer_name TEXT,
    comments      TEXT
);

CREATE TABLE staging.listings (
    id                                           TEXT,
    listing_url                                  TEXT,
    scrape_id                                    TEXT,
    last_scraped                                 TEXT,
    source                                       TEXT,
    name                                         TEXT,
    description                                  TEXT,
    neighborhood_overview                        TEXT,
    picture_url                                  TEXT,
    host_id                                      TEXT,
    host_url                                     TEXT,
    host_name                                    TEXT,
    host_since                                   TEXT,
    host_location                                TEXT,
    host_about                                   TEXT,
    host_response_time                           TEXT,
    host_response_rate                           TEXT,
    host_acceptance_rate                         TEXT,
    host_is_superhost                            TEXT,
    host_thumbnail_url                           TEXT,
    host_picture_url                             TEXT,
    host_neighbourhood                           TEXT,
    host_listings_count                          TEXT,
    host_total_listings_count                    TEXT,
    host_verifications                           TEXT,
    host_has_profile_pic                         TEXT,
    host_identity_verified                       TEXT,
    neighbourhood                                TEXT,
    neighbourhood_cleansed                       TEXT,
    neighbourhood_group_cleansed                 TEXT,
    latitude                                     TEXT,
    longitude                                    TEXT,
    property_type                                TEXT,
    room_type                                    TEXT,
    accommodates                                 TEXT,
    bathrooms                                    TEXT,
    bathrooms_text                               TEXT,
    bedrooms                                     TEXT,
    beds                                         TEXT,
    amenities                                    TEXT,
    price                                        TEXT,
    minimum_nights                               TEXT,
    maximum_nights                               TEXT,
    minimum_minimum_nights                       TEXT,
    maximum_minimum_nights                       TEXT,
    minimum_maximum_nights                       TEXT,
    maximum_maximum_nights                       TEXT,
    minimum_nights_avg_ntm                       TEXT,
    maximum_nights_avg_ntm                       TEXT,
    calendar_updated                             TEXT,
    has_availability                             TEXT,
    availability_30                              TEXT,
    availability_60                              TEXT,
    availability_90                              TEXT,
    availability_365                             TEXT,
    calendar_last_scraped                        TEXT,
    number_of_reviews                            TEXT,
    number_of_reviews_ltm                        TEXT,
    number_of_reviews_l30d                       TEXT,
    availability_eoy                             TEXT,
    number_of_reviews_ly                         TEXT,
    estimated_occupancy_l365d                    TEXT,
    estimated_revenue_l365d                      TEXT,
    first_review                                 TEXT,
    last_review                                  TEXT,
    review_scores_rating                         TEXT,
    review_scores_accuracy                       TEXT,
    review_scores_cleanliness                    TEXT,
    review_scores_checkin                        TEXT,
    review_scores_communication                  TEXT,
    review_scores_location                       TEXT,
    review_scores_value                          TEXT,
    license                                      TEXT,
    instant_bookable                             TEXT,
    calculated_host_listings_count               TEXT,
    calculated_host_listings_count_entire_homes  TEXT,
    calculated_host_listings_count_private_rooms TEXT,
    calculated_host_listings_count_shared_rooms  TEXT,
    reviews_per_month                            TEXT
);

-- =============================================================================
-- CORE — camada tipada e íntegra
--
-- Decisões de modelagem:
--   * neighbourhood_group / neighbourhood_group_cleansed omitidos (100% nulos
--     no dataset de Chicago — a cidade não usa agrupamento de bairros).
--   * host_response_rate / host_acceptance_rate armazenados como NUMERIC(5,2)
--     (origem traz "95%"; o sufixo é removido na carga).
--   * Preços ("$1,250.00" na origem) viram NUMERIC(10,2) na carga.
--   * calendar tem PK composta (listing_id, date): um preço por anúncio/dia.
-- =============================================================================

CREATE TABLE core.neighbourhoods (
    neighbourhood TEXT PRIMARY KEY
);

CREATE TABLE core.listings (
    id                                           BIGINT PRIMARY KEY,
    listing_url                                  TEXT,
    scrape_id                                    BIGINT,
    last_scraped                                 DATE,
    source                                       TEXT,
    name                                         TEXT,
    description                                  TEXT,
    neighborhood_overview                        TEXT,
    picture_url                                  TEXT,
    host_id                                      BIGINT,
    host_url                                     TEXT,
    host_name                                    TEXT,
    host_since                                   DATE,
    host_location                                TEXT,
    host_about                                   TEXT,
    host_response_time                           TEXT,
    host_response_rate                           NUMERIC(5,2),   -- % convertido (ex.: '95%' -> 95.00)
    host_acceptance_rate                         NUMERIC(5,2),
    host_is_superhost                            BOOLEAN,
    host_thumbnail_url                           TEXT,
    host_picture_url                             TEXT,
    host_neighbourhood                           TEXT,
    host_listings_count                          INTEGER,
    host_total_listings_count                    INTEGER,
    host_verifications                           TEXT,
    host_has_profile_pic                         BOOLEAN,
    host_identity_verified                       BOOLEAN,
    neighbourhood                                TEXT,
    neighbourhood_cleansed                       TEXT,
    latitude                                     NUMERIC(9,6),
    longitude                                    NUMERIC(9,6),
    property_type                                TEXT,
    room_type                                    TEXT,
    accommodates                                 INTEGER,
    bathrooms                                    NUMERIC(4,1),
    bathrooms_text                               TEXT,
    bedrooms                                     INTEGER,
    beds                                         INTEGER,
    amenities                                    TEXT,
    price                                        NUMERIC(10,2),
    minimum_nights                               INTEGER,
    maximum_nights                               INTEGER,
    minimum_minimum_nights                       INTEGER,
    maximum_minimum_nights                       INTEGER,
    minimum_maximum_nights                       INTEGER,
    -- A origem usa 2.147.483.647 (INT32 máximo) como sentinela de "sem limite"
    -- em maximum_maximum_nights; a média anual (avg_ntm) herda essa magnitude
    -- (máx. observado: ~529,5 mi), por isso NUMERIC(12,2) e não (8,2).
    maximum_maximum_nights                       INTEGER,
    minimum_nights_avg_ntm                       NUMERIC(12,2),
    maximum_nights_avg_ntm                       NUMERIC(12,2),
    calendar_updated                             TEXT,
    has_availability                             BOOLEAN,
    availability_30                              INTEGER,
    availability_60                              INTEGER,
    availability_90                              INTEGER,
    availability_365                             INTEGER,
    calendar_last_scraped                        DATE,
    number_of_reviews                            INTEGER,
    number_of_reviews_ltm                        INTEGER,
    number_of_reviews_l30d                       INTEGER,
    availability_eoy                             INTEGER,
    number_of_reviews_ly                         INTEGER,
    estimated_occupancy_l365d                    INTEGER,
    estimated_revenue_l365d                      NUMERIC(12,2),
    first_review                                 DATE,
    last_review                                  DATE,
    review_scores_rating                         NUMERIC(3,2),
    review_scores_accuracy                       NUMERIC(3,2),
    review_scores_cleanliness                    NUMERIC(3,2),
    review_scores_checkin                        NUMERIC(3,2),
    review_scores_communication                  NUMERIC(3,2),
    review_scores_location                       NUMERIC(3,2),
    review_scores_value                          NUMERIC(3,2),
    license                                      TEXT,
    instant_bookable                             BOOLEAN,
    calculated_host_listings_count               INTEGER,
    calculated_host_listings_count_entire_homes  INTEGER,
    calculated_host_listings_count_private_rooms INTEGER,
    calculated_host_listings_count_shared_rooms  INTEGER,
    reviews_per_month                            NUMERIC(6,2),
    -- Flag derivada na limpeza (03_cleaning.sql): outlier de preço pela regra
    -- de Tukey/IQR. Outliers são SINALIZADOS, nunca removidos — a decisão de
    -- incluí-los ou não pertence a cada análise, não ao pipeline.
    price_is_outlier                             BOOLEAN
);

CREATE TABLE core.calendar (
    listing_id      BIGINT NOT NULL REFERENCES core.listings (id),
    date            DATE   NOT NULL,
    available       BOOLEAN,
    price           NUMERIC(10,2),
    adjusted_price  NUMERIC(10,2),
    minimum_nights  INTEGER,
    maximum_nights  INTEGER,
    PRIMARY KEY (listing_id, date)
);

CREATE TABLE core.reviews (
    id            BIGINT PRIMARY KEY,
    listing_id    BIGINT NOT NULL REFERENCES core.listings (id),
    date          DATE,
    reviewer_id   BIGINT,
    reviewer_name TEXT,
    comments      TEXT
);

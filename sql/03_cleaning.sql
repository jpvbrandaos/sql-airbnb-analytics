-- =============================================================================
-- 03_cleaning.sql — Transformação staging -> core
-- =============================================================================
-- Regras de limpeza (decisões documentadas):
--
--   1. Strings vazias e 'N/A' viram NULL. A origem usa as duas formas para
--      "sem informação" (ex.: host_response_rate tem 618 vazios e 548 'N/A').
--   2. Preços: remoção de '$' e separador de milhar ("$1,250.00" -> 1250.00).
--      Preços NULL (835 listings sem preço) são MANTIDOS como NULL — sem
--      imputação. Análises de preço devem filtrar explicitamente.
--   3. Booleanos: 't'/'f' da origem -> TRUE/FALSE nativos.
--   4. Percentuais: '95%' -> 95.00 (NUMERIC).
--   5. Inteiros que chegam como decimal ('1.0') passam por ::NUMERIC::INTEGER.
--   6. Registros órfãos (listing_id sem correspondente em listings) são
--      DESCARTADOS para garantir integridade referencial, com contagem
--      registrada em core.cleaning_log.
--   7. Outliers de preço (regra de Tukey: fora de [Q1-1.5*IQR, Q3+1.5*IQR])
--      são SINALIZADOS em price_is_outlier, nunca removidos.
--
-- Re-executável: TRUNCATE no início; log zerado a cada execução.
--
-- Execução:
--   docker compose exec postgres psql -U airbnb -d airbnb_chicago -f /sql/03_cleaning.sql
-- =============================================================================

-- Log de auditoria da limpeza ------------------------------------------------

DROP TABLE IF EXISTS core.cleaning_log;
CREATE TABLE core.cleaning_log (
    evento       TEXT,
    quantidade   BIGINT,
    detalhe      TEXT,
    executado_em TIMESTAMPTZ DEFAULT now()
);

TRUNCATE core.reviews, core.calendar, core.listings, core.neighbourhoods;

-- 1. neighbourhoods -----------------------------------------------------------
-- neighbourhood_group omitido: 100% nulo no dataset de Chicago.

INSERT INTO core.neighbourhoods (neighbourhood)
SELECT NULLIF(btrim(neighbourhood), '')
FROM staging.neighbourhoods
WHERE NULLIF(btrim(neighbourhood), '') IS NOT NULL;

-- 2. listings -----------------------------------------------------------------

INSERT INTO core.listings (
    id, listing_url, scrape_id, last_scraped, source, name, description,
    neighborhood_overview, picture_url, host_id, host_url, host_name,
    host_since, host_location, host_about, host_response_time,
    host_response_rate, host_acceptance_rate, host_is_superhost,
    host_thumbnail_url, host_picture_url, host_neighbourhood,
    host_listings_count, host_total_listings_count, host_verifications,
    host_has_profile_pic, host_identity_verified, neighbourhood,
    neighbourhood_cleansed, latitude, longitude, property_type, room_type,
    accommodates, bathrooms, bathrooms_text, bedrooms, beds, amenities, price,
    minimum_nights, maximum_nights, minimum_minimum_nights,
    maximum_minimum_nights, minimum_maximum_nights, maximum_maximum_nights,
    minimum_nights_avg_ntm, maximum_nights_avg_ntm, calendar_updated,
    has_availability, availability_30, availability_60, availability_90,
    availability_365, calendar_last_scraped, number_of_reviews,
    number_of_reviews_ltm, number_of_reviews_l30d, availability_eoy,
    number_of_reviews_ly, estimated_occupancy_l365d, estimated_revenue_l365d,
    first_review, last_review, review_scores_rating, review_scores_accuracy,
    review_scores_cleanliness, review_scores_checkin,
    review_scores_communication, review_scores_location, review_scores_value,
    license, instant_bookable, calculated_host_listings_count,
    calculated_host_listings_count_entire_homes,
    calculated_host_listings_count_private_rooms,
    calculated_host_listings_count_shared_rooms, reviews_per_month
)
SELECT
    id::BIGINT,
    NULLIF(listing_url, ''),
    NULLIF(scrape_id, '')::BIGINT,
    NULLIF(last_scraped, '')::DATE,
    NULLIF(source, ''),
    NULLIF(name, ''),
    NULLIF(description, ''),
    NULLIF(neighborhood_overview, ''),
    NULLIF(picture_url, ''),
    NULLIF(host_id, '')::BIGINT,
    NULLIF(host_url, ''),
    NULLIF(host_name, ''),
    NULLIF(host_since, '')::DATE,
    NULLIF(host_location, ''),
    NULLIF(host_about, ''),
    NULLIF(NULLIF(host_response_time, ''), 'N/A'),                    -- regra 1
    NULLIF(NULLIF(REPLACE(host_response_rate, '%', ''), ''), 'N/A')::NUMERIC(5,2),  -- regra 4
    NULLIF(NULLIF(REPLACE(host_acceptance_rate, '%', ''), ''), 'N/A')::NUMERIC(5,2),
    NULLIF(host_is_superhost, '')::BOOLEAN,                           -- regra 3
    NULLIF(host_thumbnail_url, ''),
    NULLIF(host_picture_url, ''),
    NULLIF(host_neighbourhood, ''),
    NULLIF(host_listings_count, '')::NUMERIC::INTEGER,                -- regra 5
    NULLIF(host_total_listings_count, '')::NUMERIC::INTEGER,
    NULLIF(host_verifications, ''),
    NULLIF(host_has_profile_pic, '')::BOOLEAN,
    NULLIF(host_identity_verified, '')::BOOLEAN,
    NULLIF(neighbourhood, ''),
    NULLIF(neighbourhood_cleansed, ''),
    NULLIF(latitude, '')::NUMERIC(9,6),
    NULLIF(longitude, '')::NUMERIC(9,6),
    NULLIF(property_type, ''),
    NULLIF(room_type, ''),
    NULLIF(accommodates, '')::NUMERIC::INTEGER,
    NULLIF(bathrooms, '')::NUMERIC(4,1),
    NULLIF(bathrooms_text, ''),
    NULLIF(bedrooms, '')::NUMERIC::INTEGER,
    NULLIF(beds, '')::NUMERIC::INTEGER,
    NULLIF(amenities, ''),
    NULLIF(REGEXP_REPLACE(price, '[$,]', '', 'g'), '')::NUMERIC(10,2), -- regra 2
    NULLIF(minimum_nights, '')::NUMERIC::INTEGER,
    NULLIF(maximum_nights, '')::NUMERIC::INTEGER,
    NULLIF(minimum_minimum_nights, '')::NUMERIC::INTEGER,
    NULLIF(maximum_minimum_nights, '')::NUMERIC::INTEGER,
    NULLIF(minimum_maximum_nights, '')::NUMERIC::INTEGER,
    NULLIF(maximum_maximum_nights, '')::NUMERIC::INTEGER,
    NULLIF(minimum_nights_avg_ntm, '')::NUMERIC(12,2),
    NULLIF(maximum_nights_avg_ntm, '')::NUMERIC(12,2),
    NULLIF(calendar_updated, ''),
    NULLIF(has_availability, '')::BOOLEAN,
    NULLIF(availability_30, '')::NUMERIC::INTEGER,
    NULLIF(availability_60, '')::NUMERIC::INTEGER,
    NULLIF(availability_90, '')::NUMERIC::INTEGER,
    NULLIF(availability_365, '')::NUMERIC::INTEGER,
    NULLIF(calendar_last_scraped, '')::DATE,
    NULLIF(number_of_reviews, '')::NUMERIC::INTEGER,
    NULLIF(number_of_reviews_ltm, '')::NUMERIC::INTEGER,
    NULLIF(number_of_reviews_l30d, '')::NUMERIC::INTEGER,
    NULLIF(availability_eoy, '')::NUMERIC::INTEGER,
    NULLIF(number_of_reviews_ly, '')::NUMERIC::INTEGER,
    NULLIF(estimated_occupancy_l365d, '')::NUMERIC::INTEGER,
    NULLIF(estimated_revenue_l365d, '')::NUMERIC(12,2),
    NULLIF(first_review, '')::DATE,
    NULLIF(last_review, '')::DATE,
    NULLIF(review_scores_rating, '')::NUMERIC(3,2),
    NULLIF(review_scores_accuracy, '')::NUMERIC(3,2),
    NULLIF(review_scores_cleanliness, '')::NUMERIC(3,2),
    NULLIF(review_scores_checkin, '')::NUMERIC(3,2),
    NULLIF(review_scores_communication, '')::NUMERIC(3,2),
    NULLIF(review_scores_location, '')::NUMERIC(3,2),
    NULLIF(review_scores_value, '')::NUMERIC(3,2),
    NULLIF(license, ''),
    NULLIF(instant_bookable, '')::BOOLEAN,
    NULLIF(calculated_host_listings_count, '')::NUMERIC::INTEGER,
    NULLIF(calculated_host_listings_count_entire_homes, '')::NUMERIC::INTEGER,
    NULLIF(calculated_host_listings_count_private_rooms, '')::NUMERIC::INTEGER,
    NULLIF(calculated_host_listings_count_shared_rooms, '')::NUMERIC::INTEGER,
    NULLIF(reviews_per_month, '')::NUMERIC(6,2)
FROM staging.listings;

INSERT INTO core.cleaning_log (evento, quantidade, detalhe)
SELECT 'listings sem preço (mantidos como NULL)',
       count(*),
       'Regra 2: sem imputação; análises de preço filtram price IS NOT NULL'
FROM core.listings WHERE price IS NULL;

-- 3. calendar -----------------------------------------------------------------
-- Órfãs (listing_id ausente em listings) são descartadas — regra 6.

INSERT INTO core.cleaning_log (evento, quantidade, detalhe)
SELECT 'calendar: órfãs descartadas',
       count(*),
       'listing_id sem correspondente em core.listings'
FROM staging.calendar s
LEFT JOIN core.listings l ON s.listing_id::BIGINT = l.id
WHERE l.id IS NULL;

INSERT INTO core.calendar (listing_id, date, available, price,
                           adjusted_price, minimum_nights, maximum_nights)
SELECT
    s.listing_id::BIGINT,
    s.date::DATE,
    NULLIF(s.available, '')::BOOLEAN,
    NULLIF(REGEXP_REPLACE(s.price, '[$,]', '', 'g'), '')::NUMERIC(10,2),
    NULLIF(REGEXP_REPLACE(s.adjusted_price, '[$,]', '', 'g'), '')::NUMERIC(10,2),
    NULLIF(s.minimum_nights, '')::NUMERIC::INTEGER,
    NULLIF(s.maximum_nights, '')::NUMERIC::INTEGER
FROM staging.calendar s
JOIN core.listings l ON s.listing_id::BIGINT = l.id;

-- 4. reviews ------------------------------------------------------------------

INSERT INTO core.cleaning_log (evento, quantidade, detalhe)
SELECT 'reviews: órfãs descartadas',
       count(*),
       'listing_id sem correspondente em core.listings'
FROM staging.reviews s
LEFT JOIN core.listings l ON s.listing_id::BIGINT = l.id
WHERE l.id IS NULL;

INSERT INTO core.reviews (id, listing_id, date, reviewer_id, reviewer_name, comments)
SELECT
    s.id::BIGINT,
    s.listing_id::BIGINT,
    NULLIF(s.date, '')::DATE,
    NULLIF(s.reviewer_id, '')::BIGINT,
    NULLIF(s.reviewer_name, ''),
    NULLIF(s.comments, '')
FROM staging.reviews s
JOIN core.listings l ON s.listing_id::BIGINT = l.id;

-- 5. Outliers de preço — sinalizados, não removidos (regra 7) ------------------
-- Regra de Tukey sobre listings com preço: fora de [Q1 - 1.5*IQR, Q3 + 1.5*IQR].

WITH stats AS (
    SELECT percentile_cont(0.25) WITHIN GROUP (ORDER BY price) AS q1,
           percentile_cont(0.75) WITHIN GROUP (ORDER BY price) AS q3
    FROM core.listings
    WHERE price IS NOT NULL
)
UPDATE core.listings l
SET price_is_outlier = (l.price < s.q1 - 1.5 * (s.q3 - s.q1)
                     OR l.price > s.q3 + 1.5 * (s.q3 - s.q1))
FROM stats s
WHERE l.price IS NOT NULL;

INSERT INTO core.cleaning_log (evento, quantidade, detalhe)
SELECT 'listings: outliers de preço sinalizados',
       count(*),
       'Regra de Tukey (1.5*IQR); flag price_is_outlier, sem remoção'
FROM core.listings WHERE price_is_outlier;

-- =============================================================================
-- Validação final: staging vs core, com justificativa para cada diferença
-- =============================================================================

SELECT * FROM core.cleaning_log ORDER BY executado_em;

WITH comparacao (tabela, linhas_staging, linhas_core) AS (
    VALUES
        ('neighbourhoods', (SELECT count(*) FROM staging.neighbourhoods), (SELECT count(*) FROM core.neighbourhoods)),
        ('listings',       (SELECT count(*) FROM staging.listings),       (SELECT count(*) FROM core.listings)),
        ('calendar',       (SELECT count(*) FROM staging.calendar),       (SELECT count(*) FROM core.calendar)),
        ('reviews',        (SELECT count(*) FROM staging.reviews),        (SELECT count(*) FROM core.reviews))
)
SELECT tabela,
       linhas_staging,
       linhas_core,
       linhas_staging - linhas_core AS diferenca,
       CASE
           WHEN linhas_staging = linhas_core THEN 'OK — sem descarte'
           WHEN tabela IN ('calendar', 'reviews') THEN
                'OK — órfãs descartadas (ver core.cleaning_log)'
           ELSE 'INVESTIGAR — diferença não justificada'
       END AS justificativa
FROM comparacao
ORDER BY tabela;

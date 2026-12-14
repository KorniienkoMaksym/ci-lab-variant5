SET search_path TO airq, public;

-- 1. Довідник зливових колекторів
CREATE TABLE storm_collector (
    collector_id       INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code               VARCHAR(20) NOT NULL UNIQUE,
    name               VARCHAR(150) NOT NULL,
    district_id        INTEGER NOT NULL REFERENCES district(district_id),
    depth_cm           NUMERIC(6, 1) NOT NULL CHECK (depth_cm > 0),
    diameter_mm        INTEGER NOT NULL CHECK (diameter_mm > 0),
    installed_on       DATE NOT NULL,
    has_backflow_valve BOOLEAN NOT NULL DEFAULT TRUE
);

-- 2. Опади по районах (мм/год)
CREATE TABLE rainfall (
    rainfall_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    district_id  INTEGER NOT NULL REFERENCES district(district_id),
    measured_at  TIMESTAMPTZ NOT NULL,
    rain_mm_h    NUMERIC(6, 2) NOT NULL CHECK (rain_mm_h >= 0),
    UNIQUE (district_id, measured_at)
);

-- 3. Рівень води в колекторах (см)
CREATE TABLE level_reading (
    reading_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    collector_id INTEGER NOT NULL REFERENCES storm_collector(collector_id) ON DELETE CASCADE,
    measured_at  TIMESTAMPTZ NOT NULL,
    level_cm     NUMERIC(6, 1) NOT NULL CHECK (level_cm >= 0),
    UNIQUE (collector_id, measured_at)
);

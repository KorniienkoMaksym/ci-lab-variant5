SET search_path TO airq, public;

-- 1. Обчислювана площа поперечного перерізу колектора (м²)
ALTER TABLE storm_collector
    ADD COLUMN cross_section_m2 NUMERIC(6, 3)
    GENERATED ALWAYS AS (round((pi() * power((diameter_mm / 1000.0) / 2.0, 2))::numeric, 3)) STORED;

-- 2. Журнал тривог переповнення колекторів (> 80% глибини)
CREATE TABLE collector_alert (
    c_alert_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    collector_id  INTEGER NOT NULL REFERENCES storm_collector(collector_id) ON DELETE CASCADE,
    started_at    TIMESTAMPTZ NOT NULL,
    ended_at      TIMESTAMPTZ CHECK (ended_at > started_at),
    peak_level_cm NUMERIC(6, 1) NOT NULL,
    fill_pct      NUMERIC(5, 1) NOT NULL CHECK (fill_pct > 80.0),
    UNIQUE (collector_id, started_at)
);

-- 3. Частковий індекс для швидкого пошуку критичних переповнень мережі
CREATE INDEX level_reading_critical_idx
    ON level_reading (measured_at DESC, collector_id)
    WHERE level_cm > 140;

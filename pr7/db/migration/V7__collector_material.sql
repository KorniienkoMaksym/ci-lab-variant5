SET search_path TO airq, public;

-- Крок 1: додаємо стовпець без обмеження NOT NULL
ALTER TABLE storm_collector ADD COLUMN material VARCHAR(30);

-- Крок 2: заповнюємо значення для існуючих 6 колекторів
UPDATE storm_collector
SET material = CASE
    WHEN diameter_mm >= 1300 THEN 'залізобетон'
    ELSE 'поліетилен (ПНД)'
END
WHERE material IS NULL;

-- Крок 3: встановлюємо обмеження NOT NULL
ALTER TABLE storm_collector ALTER COLUMN material SET NOT NULL;

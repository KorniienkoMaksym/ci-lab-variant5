-- V9__kb_storm.sql — База знань варіанта 3 «Зливові колектори» (домен 'storm')

-- 1. Подання фактів: добові ознаки кожного колектора
CREATE VIEW kb.v_facts_storm AS
WITH r_dist AS (
    SELECT rf.district_id,
           (rf.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day,
           sum(rf.rain_mm_h) AS rain_sum_mm
    FROM airq.rainfall rf
    GROUP BY rf.district_id, (rf.measured_at AT TIME ZONE 'Europe/Kyiv')::date
),
h AS (
    SELECT sc.code AS obj,
           sc.district_id,
           sc.depth_cm,
           lr.measured_at,
           (lr.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day,
           lr.level_cm,
           lr.level_cm / nullif(sc.depth_cm, 0) AS fill_ratio,
           lr.level_cm - lag(lr.level_cm) OVER (
               PARTITION BY sc.code ORDER BY lr.measured_at
           ) AS rise_cm_h
    FROM airq.level_reading lr
    JOIN airq.storm_collector sc ON sc.collector_id = lr.collector_id
),
cal AS (
    SELECT sc.code AS obj,
           sc.district_id,
           sc.depth_cm,
           d::date AS day
    FROM airq.storm_collector sc,
         generate_series(
             (SELECT min(day) FROM h),
             (SELECT max(day) FROM h),
             interval '1 day'
         ) d
),
daily AS (
    SELECT c.obj,
           c.day,
           max(h.fill_ratio) AS h_max_ratio,
           max(h.rise_cm_h) AS rise_rate_max,
           count(*) FILTER (WHERE h.fill_ratio >= 0.80) AS hours_above_80,
           coalesce(rd.rain_sum_mm, 0) AS rain_sum,
           avg(h.fill_ratio) FILTER (
               WHERE extract(hour FROM h.measured_at AT TIME ZONE 'Europe/Kyiv') >= 18
           ) AS end_fill_ratio,
           count(h.measured_at) / 24.0 AS completeness
    FROM cal c
    LEFT JOIN h ON h.obj = c.obj AND h.day = c.day
    LEFT JOIN r_dist rd ON rd.district_id = c.district_id AND rd.day = c.day
    GROUP BY c.obj, c.day, rd.rain_sum_mm
)
SELECT d.day, d.obj, v.attr, round(v.value::numeric, 3) AS value
FROM daily d
CROSS JOIN LATERAL (VALUES
    ('h_max_ratio',    d.h_max_ratio),
    ('rise_rate_max',  d.rise_rate_max),
    ('rain_sum',       d.rain_sum),
    ('hours_above_80', d.hours_above_80::numeric),
    ('end_fill_ratio', d.end_fill_ratio),
    ('completeness',   d.completeness)
) AS v(attr, value);

INSERT INTO kb.domain VALUES (
    'storm',
    'Діагностика зливових колекторів',
    'kb.v_facts_storm'
);

-- 2. Словник понять
INSERT INTO kb.attribute (domain, attr, kind, unit, description) VALUES
('storm', 'h_max_ratio',    'measured', 'частка', 'Максимальне заповнення колектора за добу (h_max / глибина)'),
('storm', 'rise_rate_max',  'measured', 'см/год', 'Максимальна швидкість зростання рівня води за годину'),
('storm', 'rain_sum',       'measured', 'мм',     'Добова сума опадів у районі колектора'),
('storm', 'hours_above_80', 'measured', 'год',    'Кількість годин за добу із заповненням >= 80%'),
('storm', 'end_fill_ratio', 'measured', 'частка', 'Середнє заповнення наприкінці доби (18:00-23:00)'),
('storm', 'completeness',   'measured', 'частка', 'Частка годин доби з вимірами рівня (0..1)'),

('storm', 'data_ok',           'derived', NULL, 'Дані доби достатньо повні'),
('storm', 'data_gap',          'derived', NULL, 'Пропуск даних за добу'),
('storm', 'overflow_risk',     'derived', NULL, 'Ризик переповнення колектора'),
('storm', 'blockage',          'derived', NULL, 'Імовірне засмічення (повільний спад після зливи)'),
('storm', 'rise_without_rain', 'derived', NULL, 'Різке зростання рівня без опадів (підпір або збій датчика)'),

('storm', 'warn_traffic',      'action', NULL, 'Попередити дорожні служби / перекрити підтоплювані ділянки'),
('storm', 'dispatch_cleaning', 'action', NULL, 'Направити бригаду прочистки колектора'),
('storm', 'maintenance',       'action', NULL, 'Створити заявку на перевірку датчика та зв''язку');

-- 3. Правила (10 правил: якість даних, 2 ланцюжки, дія maintenance через АБО)
INSERT INTO kb.rule (rule_id, domain, conclusion, cf, priority, explanation, source) VALUES
('S01', 'storm', 'data_ok',           1.00, 10, 'Є щонайменше 75% погодинних вимірів за добу', 'Регламент мережі'),
('S02', 'storm', 'data_gap',          1.00, 10, 'Менше 75% погодинних вимірів за добу', 'Регламент мережі'),
('S03', 'storm', 'overflow_risk',     0.90,  5, 'Максимальне заповнення >= 80% глибини колектора', 'Норматив водовідведення'),
('S04', 'storm', 'overflow_risk',     0.80,  5, 'Рівень зростає швидше за 35 см/год під час зливи', 'Інженер-гідротехнік'),
('S05', 'storm', 'blockage',          0.75,  5, 'Після значних опадів (>10 мм) високий рівень тримається ввечері (>=55%)', 'Інженер-гідротехнік'),
('S06', 'storm', 'rise_without_rain', 0.80,  5, 'Рівень росте швидше за 25 см/год при опадах < 2 мм/добу', 'Інженер-гідротехнік'),
('S07', 'storm', 'warn_traffic',      0.90,  1, 'Ризик переповнення за повних даних — попередити служби руху', 'Регламент диспетчерської'),
('S08', 'storm', 'dispatch_cleaning', 0.85,  1, 'Імовірне засмічення за повних даних — бригада прочистки', 'Регламент диспетчерської'),
('S09', 'storm', 'maintenance',       0.60,  1, 'Пропуск даних — перевірити зв''язок та живлення датчика', 'Регламент мережі'),
('S10', 'storm', 'maintenance',       0.75,  1, 'Зростання рівня без опадів — перевірити датчик і підпір', 'Регламент мережі');

INSERT INTO kb.rule_condition (rule_id, attr, op, value) VALUES
('S01', 'completeness', '>=', 0.75),
('S02', 'completeness', '<',  0.75),
('S03', 'h_max_ratio',  '>=', 0.80),
('S04', 'rise_rate_max', '>', 35),
('S04', 'rain_sum',      '>', 10),
('S05', 'rain_sum',      '>', 10),
('S05', 'end_fill_ratio', '>=', 0.55),
('S06', 'rise_rate_max', '>', 25),
('S06', 'rain_sum',      '<', 2),
('S07', 'overflow_risk', 'is', NULL),
('S07', 'data_ok',       'is', NULL),
('S08', 'blockage',      'is', NULL),
('S08', 'data_ok',       'is', NULL),
('S09', 'data_gap',      'is', NULL),
('S10', 'rise_without_rain', 'is', NULL);

-- 4. Еталонні випадки (4 випадки, 11 очікувань)
INSERT INTO kb.test_case VALUES
('S-T1', 'storm', 'Злива з критичним наповненням і ризиком переповнення'),
('S-T2', 'storm', 'Повільний спад після дощу (засмічення)'),
('S-T3', 'storm', 'Зростання рівня без опадів (збій датчика або підпір)'),
('S-T4', 'storm', 'Нормальний сухий день');

INSERT INTO kb.test_fact (case_id, attr, value)
SELECT c, a, v FROM (VALUES
('S-T1', 'h_max_ratio', 0.92), ('S-T1', 'rise_rate_max', 42), ('S-T1', 'rain_sum', 38),
('S-T1', 'hours_above_80', 2), ('S-T1', 'end_fill_ratio', 0.35), ('S-T1', 'completeness', 1.0),

('S-T2', 'h_max_ratio', 0.72), ('S-T2', 'rise_rate_max', 20), ('S-T2', 'rain_sum', 25),
('S-T2', 'hours_above_80', 0), ('S-T2', 'end_fill_ratio', 0.62), ('S-T2', 'completeness', 1.0),

('S-T3', 'h_max_ratio', 0.55), ('S-T3', 'rise_rate_max', 32), ('S-T3', 'rain_sum', 0.0),
('S-T3', 'hours_above_80', 0), ('S-T3', 'end_fill_ratio', 0.25), ('S-T3', 'completeness', 1.0),

('S-T4', 'h_max_ratio', 0.22), ('S-T4', 'rise_rate_max', 3),  ('S-T4', 'rain_sum', 0.0),
('S-T4', 'hours_above_80', 0), ('S-T4', 'end_fill_ratio', 0.18), ('S-T4', 'completeness', 1.0)
) t(c, a, v);

INSERT INTO kb.test_expect (case_id, conclusion, expected, min_cf) VALUES
('S-T1', 'warn_traffic',      true,  0.80),
('S-T1', 'dispatch_cleaning', false, 0),
('S-T1', 'maintenance',       false, 0),

('S-T2', 'dispatch_cleaning', true,  0.60),
('S-T2', 'warn_traffic',      false, 0),

('S-T3', 'maintenance',       true,  0.55),
('S-T3', 'warn_traffic',      false, 0),
('S-T3', 'dispatch_cleaning', false, 0),

('S-T4', 'warn_traffic',      false, 0),
('S-T4', 'dispatch_cleaning', false, 0),
('S-T4', 'maintenance',       false, 0);

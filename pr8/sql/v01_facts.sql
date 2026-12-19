SELECT day, obj, attr, value
FROM kb.v_facts_storm
WHERE day BETWEEN date '2025-11-10' AND date '2025-11-12'
ORDER BY day, obj, attr;

SELECT * FROM kb.infer('storm', date '2025-11-10', date '2025-11-12');

SELECT f.day, f.obj, f.attr AS action, f.cf,
       string_agg(fr.rule_id || ' (' || fr.cf || ')', ', ' ORDER BY fr.rule_id) AS by_rules
FROM kb.fact f
JOIN kb.attribute a ON a.domain = f.domain AND a.attr = f.attr AND a.kind = 'action'
JOIN kb.firing fr ON fr.domain = f.domain AND fr.day = f.day AND fr.obj = f.obj
JOIN kb.rule r ON r.rule_id = fr.rule_id AND r.conclusion = f.attr
WHERE f.domain = 'storm' AND f.derived
GROUP BY f.day, f.obj, f.attr, f.cf
ORDER BY f.day, f.obj, f.attr;

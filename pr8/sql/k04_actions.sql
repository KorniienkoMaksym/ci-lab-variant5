SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- k04. Рекомендовані дії диспетчеру за тиждень: станція × доба (CF об'єднано за всіма правилами)
SELECT f.obj, f.day, f.attr AS action, f.cf,
       string_agg(fr.rule_id || ' (' || fr.cf || ')', ', ' ORDER BY fr.rule_id) AS by_rules
FROM kb.fact f
JOIN kb.attribute a ON a.domain = f.domain AND a.attr = f.attr AND a.kind = 'action'
JOIN kb.firing fr ON fr.domain = f.domain AND fr.day = f.day AND fr.obj = f.obj
JOIN kb.rule r ON r.rule_id = fr.rule_id AND r.conclusion = f.attr
WHERE f.domain = 'air' AND f.derived
GROUP BY f.obj, f.day, f.attr, f.cf
ORDER BY f.day, f.obj, f.attr;

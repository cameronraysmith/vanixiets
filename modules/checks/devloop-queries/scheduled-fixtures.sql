-- Fixture rows for the scheduled_run query of
-- checks.x86_64-linux.devloop-queries: runs that a repository's own schedule
-- started, over the repositories of main-fixtures.sql, whose runs for a push
-- or a request must not come with them.
INSERT INTO effect_runs (project_id, kind, schedule_name, name, status, error, started_at, finished_at)
SELECT v.project, 'schedule', v.schedule, v.name, v.status, v.error, c.t0 - v.started_ago, c.t0 - v.finished_ago
FROM fixture_clock c,
     (VALUES
       (2, 'hourly', 'compare', 'succeeded', NULL, interval '65 minutes', interval '64 minutes'),
       (2, 'hourly', 'compare', 'failed', 'a private line', interval '5 minutes', interval '4 minutes'),
       (2, 'hourly', 'compare', 'running', NULL, interval '1 minute', NULL),
       (2, 'nightly', E'tidy\u202e\nup', 'succeeded', NULL, interval '3 hours', interval '2 hours'),
       (2, 'weekly', 'old', 'failed', NULL, interval '73 hours', interval '72 hours'),
       (3, 'nightly', 'compare', 'succeeded', NULL, interval '31 minutes', interval '30 minutes')
     ) AS v (project, schedule, name, status, error, started_ago, finished_ago);

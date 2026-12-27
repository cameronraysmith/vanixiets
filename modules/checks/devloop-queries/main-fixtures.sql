-- Fixture rows for the main_event query of checks.x86_64-linux.devloop-queries:
-- the pushes nixbot heard of and the builds that stand for them. Commits are
-- one hexadecimal digit repeated.
INSERT INTO projects (id, forge, forge_repo_id, owner, name, default_branch, url, enabled)
OVERRIDING SYSTEM VALUE
VALUES (2, 'github', '2', 'acme', 'served', 'main', 'https://github.example/acme/served', true),
       (3, 'github', '3', 'acme', 'off', 'main', 'https://github.example/acme/off', false);

INSERT INTO builds (id, project_id, number, commit_sha, branch, pr_number, merged_pr_number, status, created_at, finished_at, effects_branch, effects_pr_number)
OVERRIDING SYSTEM VALUE
SELECT v.id, 2, v.id - 200, repeat(v.digit, 40), v.branch, NULL, v.merged_pr_number, v.status, c.t0 - interval '3 hours', c.t0 - v.finished_ago, v.effects_branch, v.effects_pr_number
FROM fixture_clock c,
     (VALUES
       -- a request's failed build, which the push of commit a took over
       (201, 'f', 'main', 5, 'failed', interval '2 hours', 'main', NULL::bigint),
       -- a request's failed build that lost its number to a second request
       (202, 'e', 'main', NULL, 'failed', interval '30 minutes', NULL, NULL),
       -- the queue's own build of commit b, which then became main
       (203, 'b', 'gitea-mq/batch/9', NULL, 'succeeded', interval '50 minutes', 'main', NULL),
       -- still running, or running again
       (204, 'c', 'main', NULL, 'building', NULL, 'main', NULL),
       -- a batch of the queue that failed, so main never moved to it
       (205, '6', 'gitea-mq/batch/10', NULL, 'failed', interval '20 minutes', NULL, NULL),
       -- green on main, but its steps ran for a request, or for a batch
       (206, 'd', 'main', NULL, 'succeeded', interval '24 minutes', 'main', 7),
       (207, '7', 'main', NULL, 'succeeded', interval '22 minutes', 'gitea-mq/batch/11', NULL)
     ) AS v (id, digit, branch, merged_pr_number, status, finished_ago, effects_branch, effects_pr_number);

INSERT INTO build_attributes (build_id, attr, system, status)
SELECT 201, 'checks.x86_64-linux.' || v.name, 'x86_64-linux', v.status
FROM (VALUES ('g-ok', 'succeeded'), ('h-ok', 'skipped_local'), ('f', 'failed'), ('e', 'failed_eval'),
             ('d', 'dependency_failed'), ('c', 'cached_failure'), ('b', 'failed'), ('a', 'failed')) AS v (name, status);

INSERT INTO effect_runs (project_id, build_id, kind, name, status, finished_at)
SELECT 2, v.build, v.kind, v.name, v.status, c.t0 - v.ago
FROM fixture_clock c,
     (VALUES
       (203, 'push', 'publish', 'failed', interval '3 minutes'),
       -- ran before main came back to the commit
       (203, 'push', 'deploy', 'succeeded', interval '40 minutes'),
       (203, 'push', 'left-out', 'skipped', interval '3 minutes'),
       (203, 'push', 'after-publish', 'dependency_failed', interval '3 minutes'),
       (203, 'push', 'stopped', 'cancelled', interval '3 minutes'),
       (203, 'push', 'running', 'running', NULL),
       (203, 'check', 'push.publish', 'failed', interval '3 minutes'),
       (203, 'tag:v1', 'publish', 'failed', interval '3 minutes'),
       (201, 'push', 'publish', 'failed', interval '3 minutes'),
       (206, 'push', 'publish', 'failed', interval '3 minutes'),
       (207, 'push', 'publish', 'failed', interval '3 minutes')
     ) AS v (build, kind, name, status, ago);

-- Checks of texts, with the end of their log as nixbot keeps it. `~` stands
-- for a commit of nines, and `!` for the line nixbot writes behind a failure.
INSERT INTO effect_runs (project_id, build_id, kind, name, status, finished_at, error)
SELECT 2, 203, v.kind, v.name, v.status, c.t0 - interval '2 minutes',
       replace(replace(v.error, '~', repeat('9', 40)), '!', E'\nerror: /run/current-system/sw/bin/bwrap failed with exit code 1')
FROM fixture_clock c,
     (VALUES
       ('push', 'default.check-texts-of-two', 'failed', E'a private line\ntexts-of-main: two findings=2 commit=~!'),
       -- the same step as a check of a request
       ('check', 'default.check-texts-of-two', 'failed', E'texts-of-main: two findings=7 commit=~!'),
       ('push', 'check-texts-of-bare', 'failed', 'texts-of-main: bare findings=2 commit=~'),
       ('push', 'default.check-texts-of-one', 'failed', 'texts-of-main: one findings=1 commit=' || repeat('8', 40) || '!'),
       ('push', 'default.check-texts-of-none', 'failed', E'a private line\ntexts-of-main: none not-judged!'),
       -- a text on main holds such a line, and the check ended otherwise
       ('push', 'default.check-texts-of-foreign', 'failed', E'texts-of-main: foreign findings=3 commit=~\nTraceback!'),
       ('push', 'default.check-texts-of-quoted', 'failed', 'README.md:7: texts-of-main: quoted findings=3 commit=~!'),
       ('push', 'default.check-texts-of-renamed', 'failed', 'texts-of-main: two findings=2 commit=~!'),
       ('push', 'default.recheck-texts-of-two', 'failed', 'texts-of-main: two findings=2 commit=~!'),
       ('push', 'default.check-texts-of-short', 'failed', 'texts-of-main: short findings=2 commit=99999!'),
       ('push', 'default.check-texts-of-zero', 'failed', 'texts-of-main: zero findings=0 commit=~!'),
       ('push', 'default.check-texts-of-long', 'failed', 'texts-of-main: long findings=12345678901234567890 commit=~!'),
       ('push', 'default.check-texts-of-silent', 'failed', NULL),
       ('push', 'default.check-texts-of-green', 'succeeded', NULL)
     ) AS v (kind, name, status, error);

INSERT INTO work_queue (kind, dedup_key, payload, created_at)
SELECT 'change', 'main-fixture-' || row_number() OVER (),
       jsonb_build_object('forge', 'github', 'forge_repo_id', v.repo, 'branch', v.branch, 'commit_sha', repeat(v.digit, 40),
                          'commit_message', v.message, 'pr_number', v.pr, 'tag', v.tag, 'actor', 'github:someone'),
       c.t0 - v.ago
FROM fixture_clock c,
     (VALUES
       ('2', 'main', 'a', E'fix:\tone\u202e\u001b\n\nthe body', NULL, NULL, interval '60 minutes'),
       ('2', 'main', 'b', 'feat: two', NULL, NULL, interval '45 minutes'),
       ('2', 'main', 'c', '', NULL, NULL, interval '30 minutes'),
       ('2', 'main', '1', 'a pull request', 9, NULL, interval '29 minutes'),
       ('2', 'main', '2', 'a tag of that name', NULL, 'main', interval '28 minutes'),
       ('2', 'gitea-mq/batch/10', '6', 'a batch', NULL, NULL, interval '27 minutes'),
       ('2', 'main', 'd', repeat('long ', 30), NULL, NULL, interval '25 minutes'),
       ('2', 'main', '7', 'feat: seven', NULL, NULL, interval '23 minutes'),
       ('2', 'topic', '3', 'another branch', NULL, NULL, interval '27 minutes'),
       ('2', 'main', '4', 'docs: [Skip CI] four', NULL, NULL, interval '26 minutes'),
       ('3', 'main', '5', 'a repository nixbot does not build', NULL, NULL, interval '25 minutes'),
       -- main goes back to a commit it had
       ('2', 'main', 'b', 'feat: two', NULL, NULL, interval '6 minutes')
     ) AS v (repo, branch, digit, message, pr, tag, ago);

INSERT INTO work_queue (kind, dedup_key, payload, created_at)
SELECT 'deliver', 'main-fixture-told-' || v.build, jsonb_build_object('kind', 'build_finished', 'build_id', v.build, 'rev', repeat(v.digit, 40)), c.t0 - v.ago
FROM fixture_clock c,
     (VALUES (201, 'a', interval '59 minutes'), (202, 'e', interval '30 minutes'), (203, 'b', interval '4 minutes'), (205, '6', interval '20 minutes')) AS v (build, digit, ago);

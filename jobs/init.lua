-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Asynchronous work: coroutines on the main thread, and tasks for the worker threads. What runs in
-- the threads is not here: jobs/worker.lua loads one file of jobs/tasks/ in each.

require("jobs.jobpool")
require("jobs.pools")
require("jobs.jobs")
require("jobs.memory")

/**
 * worker.ts — TypeScript caller-worker for the iii quickstart project.
 *
 * Registers:
 *   - math::add_two_numbers   → calls math::add on the Python worker via the engine
 *   - http::add_two_numbers   → HTTP POST /math/add-two-numbers (JSON API entry point)
 *
 * Set III_ENGINE_URL to point at the engine VM's private IP, e.g.:
 *   export III_ENGINE_URL=ws://10.0.2.X:49134
 */

import { Worker } from "iii";

const ENGINE_URL = process.env.III_ENGINE_URL ?? "ws://localhost:49134";

const worker = new Worker({ engineUrl: ENGINE_URL });

// ── RPC bridge: TypeScript → Python ─────────────────────────────────────────
worker.registerFunction(
  "math::add_two_numbers",
  async (payload: { a: number; b: number }) => {
    console.log(`math::add_two_numbers called with a=${payload.a} b=${payload.b}`);

    const result = await worker.trigger({
      function_id: "math::add",
      payload: { a: payload.a, b: payload.b },
    });

    return result;
  },
);

// ── HTTP endpoint: POST /math/add-two-numbers ─────────────────────────────────
worker.registerFunction(
  "http::add_two_numbers",
  async (payload: { body: { a: number; b: number } }) => {
    const { a, b } = payload.body;

    if (typeof a !== "number" || typeof b !== "number") {
      return {
        status_code: 400,
        body: { error: 'Both "a" and "b" must be numbers.' },
        headers: { "Content-Type": "application/json" },
      };
    }

    const result = await worker.trigger({
      function_id: "math::add_two_numbers",
      payload: { a, b },
    });

    return {
      status_code: 200,
      body: { c: result.c, running_total: result.running_total },
      headers: { "Content-Type": "application/json" },
    };
  },
);

worker.registerTrigger({
  type: "http",
  function_id: "http::add_two_numbers",
  config: { api_path: "/math/add-two-numbers", http_method: "POST" },
});

// ── Health check endpoint ─────────────────────────────────────────────────────
worker.registerFunction(
  "http::health",
  async (_payload: unknown) => ({
    status_code: 200,
    body: { status: "ok", worker: "caller-worker" },
    headers: { "Content-Type": "application/json" },
  }),
);

worker.registerTrigger({
  type: "http",
  function_id: "http::health",
  config: { api_path: "/health", http_method: "GET" },
});

console.log(`Starting caller-worker, connecting to engine at ${ENGINE_URL}`);
worker.run();

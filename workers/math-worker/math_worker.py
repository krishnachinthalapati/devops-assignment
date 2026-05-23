"""
math_worker.py — Python worker for the iii quickstart project.

Registers two functions with the iii engine:
  - math::add          → adds two numbers and tracks a running total via state
  - math::health       → simple health-check function

The worker connects to the engine over WebSocket. Set III_ENGINE_URL to point
at the engine VM's private IP, e.g.:
  export III_ENGINE_URL=ws://10.0.2.X:49134
"""

import logging
import os
from iii import Worker

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

ENGINE_URL = os.environ.get("III_ENGINE_URL", "ws://localhost:49134")

worker = Worker(engine_url=ENGINE_URL)


@worker.function("math::add")
def add_handler(payload: dict) -> dict:
    a = payload.get("a", 0)
    b = payload.get("b", 0)
    logger.info(f"math::add called with a={a}, b={b}")

    result = {"c": a + b}

    # Fetch running total from state worker
    running_total = worker.trigger(
        {
            "function_id": "state::get",
            "payload": {"scope": "math", "key": "running_total"},
        }
    )
    new_total = (running_total or 0) + result["c"]

    # Persist updated total
    worker.trigger(
        {
            "function_id": "state::set",
            "payload": {
                "scope": "math",
                "key": "running_total",
                "value": new_total,
            },
        }
    )

    result["running_total"] = new_total
    logger.info(f"math::add result={result}")
    return result


@worker.function("math::health")
def health_handler(payload: dict) -> dict:
    return {"status": "ok", "worker": "math-worker"}


if __name__ == "__main__":
    logger.info(f"Starting math-worker, connecting to engine at {ENGINE_URL}")
    worker.run()

const http = require("http");
const stateStore = {};
function stateGet(scope, key) { return stateStore[`${scope}::${key}`] || 0; }
function stateSet(scope, key, value) { stateStore[`${scope}::${key}`] = value; }
function mathAdd(a, b) {
  console.log(`[math-worker] math::add called a=${a}, b=${b}`);
  const c = a + b;
  const running_total = stateGet("math", "running_total");
  const new_total = running_total + c;
  stateSet("math", "running_total", new_total);
  console.log(`[state-worker] running_total updated to ${new_total}`);
  return { c, running_total: new_total };
}
function httpAddTwoNumbers(body) {
  const { a, b } = body;
  if (typeof a !== "number" || typeof b !== "number") {
    return { status: 400, body: { error: 'Both "a" and "b" must be numbers.' } };
  }
  const result = mathAdd(a, b);
  return { status: 200, body: { c: result.c, running_total: result.running_total } };
}
const PORT = 3111;
const server = http.createServer((req, res) => {
  res.setHeader("Content-Type", "application/json");
  if (req.method === "GET" && req.url === "/health") {
    res.writeHead(200);
    res.end(JSON.stringify({ status: "ok", worker: "caller-worker" }));
    return;
  }
  if (req.method === "POST" && req.url === "/math/add-two-numbers") {
    let body = "";
    req.on("data", (chunk) => (body += chunk));
    req.on("end", () => {
      try {
        const parsed = JSON.parse(body);
        console.log(`[api-gateway] POST /math/add-two-numbers`, parsed);
        const result = httpAddTwoNumbers(parsed);
        res.writeHead(result.status);
        res.end(JSON.stringify(result.body));
      } catch (e) {
        res.writeHead(400);
        res.end(JSON.stringify({ error: "Invalid JSON body" }));
      }
    });
    return;
  }
  res.writeHead(404);
  res.end(JSON.stringify({ error: "Not found" }));
});
server.listen(PORT, () => {
  console.log("================================================");
  console.log("  iii Quickstart - Local Multi-Worker Simulation");
  console.log("  api-gateway    -> http://localhost:3111");
  console.log("  caller-worker  -> simulated");
  console.log("  math-worker    -> simulated");
  console.log("  state-worker   -> simulated (in-memory KV)");
  console.log("================================================");
});
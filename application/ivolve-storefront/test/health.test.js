const test = require("node:test");
const assert = require("node:assert");

test("liveness contract is independent of the database", () => {
  // /healthz must never depend on MySQL: a DB outage should drain traffic
  // via /readyz, not trigger a restart loop via the liveness probe.
  const source = require("fs").readFileSync(require("path").join(__dirname, "..", "server.js"), "utf8");
  const liveness = source.split('app.get("/healthz"')[1].split("app.get")[0];
  assert.ok(!liveness.includes("db.query"), "liveness probe must not query the database");
});

test("readiness probe checks the database", () => {
  const source = require("fs").readFileSync(require("path").join(__dirname, "..", "server.js"), "utf8");
  const readiness = source.split('app.get("/readyz"')[1].split('app.get("/metrics"')[0];
  assert.ok(readiness.includes("SELECT 1"), "readiness probe must verify the database");
});

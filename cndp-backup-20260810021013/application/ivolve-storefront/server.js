/**
 * iVolve Storefront — Node/Express front-end service.
 *
 * Deployment-relevant behaviour:
 *  - /healthz  liveness  : process is alive, no dependency check (never fails on DB blips)
 *  - /readyz   readiness : verifies the MySQL connection, so a broken DB drains the pod
 *                          from the Service instead of restarting it
 *  - /metrics            : Prometheus exposition, scraped via pod annotations
 *  - SIGTERM handling    : drains in-flight requests so rolling updates are zero-downtime
 */
const express = require("express");
const morgan = require("morgan");
const fs = require("fs");
const path = require("path");
const client = require("prom-client");
const initializeDatabase = require("./db");

const app = express();
const PORT = process.env.PORT || 3000;
const APP_ENV = process.env.APP_ENV || "local";
const APP_VERSION = process.env.APP_VERSION || "dev";

// ---------------------------------------------------------------- logging
const logDir = process.env.LOG_DIR || "/app/logs";
if (!fs.existsSync(logDir)) fs.mkdirSync(logDir, { recursive: true });
const accessLogStream = fs.createWriteStream(path.join(logDir, "access.log"), { flags: "a" });

// stdout for the cluster log pipeline, file for the mounted PVC
app.use(morgan("combined", { stream: accessLogStream }));
app.use(morgan("combined"));

// ---------------------------------------------------------------- metrics
const registry = new client.Registry();
registry.setDefaultLabels({ app: "ivolve-storefront", environment: APP_ENV });
client.collectDefaultMetrics({ register: registry });

const httpRequests = new client.Counter({
  name: "http_requests_total",
  help: "Total HTTP requests",
  labelNames: ["method", "route", "status"],
  registers: [registry],
});
const httpDuration = new client.Histogram({
  name: "http_request_duration_seconds",
  help: "HTTP request latency",
  labelNames: ["method", "route", "status"],
  buckets: [0.01, 0.05, 0.1, 0.3, 0.5, 1, 3, 5],
  registers: [registry],
});

app.use((req, res, next) => {
  const stop = httpDuration.startTimer();
  res.on("finish", () => {
    const labels = { method: req.method, route: req.path, status: res.statusCode };
    httpRequests.inc(labels);
    stop(labels);
  });
  next();
});

let db = null;

// ---------------------------------------------------------------- probes
// Registered before the static handler so the SPA never shadows them.
app.get("/healthz", (_req, res) =>
  res.status(200).json({ status: "alive", service: "ivolve-storefront", version: APP_VERSION })
);

app.get("/readyz", async (_req, res) => {
  try {
    if (!db) throw new Error("database connection not initialised");
    await db.query("SELECT 1");
    res.status(200).json({ status: "ready", database: "reachable" });
  } catch (err) {
    res.status(503).json({ status: "not-ready", reason: err.message });
  }
});

app.get("/metrics", async (_req, res) => {
  res.set("Content-Type", registry.contentType);
  res.end(await registry.metrics());
});

// ---------------------------------------------------------------- routes
app.get("/api/v1/products", async (_req, res) => {
  try {
    const [rows] = await db.query("SELECT id, name, price, image FROM products");
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: "query failed" });
  }
});

app.use(express.static(path.join(__dirname, "frontend")));

// ---------------------------------------------------------------- startup
(async () => {
  db = await initializeDatabase();

  const server = app.listen(PORT, "0.0.0.0", () =>
    console.log(`ivolve-storefront ${APP_VERSION} listening on 0.0.0.0:${PORT} (${APP_ENV})`)
  );

  // Graceful drain: kubelet removes the pod from endpoints, in-flight work finishes.
  const shutdown = (signal) => {
    console.log(`received ${signal}, draining connections`);
    server.close(async () => {
      if (db) await db.end().catch(() => {});
      process.exit(0);
    });
    setTimeout(() => process.exit(1), 15000).unref();
  };
  process.on("SIGTERM", () => shutdown("SIGTERM"));
  process.on("SIGINT", () => shutdown("SIGINT"));
})();

module.exports = app;

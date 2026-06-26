# syntax=docker/dockerfile:1.7
# ---------- Stage 1: dependencies ----------
FROM node:20-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev

# ---------- Stage 2: runtime ----------
FROM node:20-alpine
RUN apk add --no-cache tini
WORKDIR /app

COPY --from=deps /app/node_modules ./node_modules
COPY --chown=node:node . .

# Log directory is a PVC mount point in-cluster; pre-create it for local runs.
RUN mkdir -p /app/logs && chown -R node:node /app

USER node
EXPOSE 3000

# tini reaps zombies and forwards SIGTERM so the graceful drain actually fires.
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "server.js"]

# Watchy key backend (https://key.zuxi.me). Build context: server/.
FROM node:24-bookworm-slim

ENV NODE_ENV=production \
    PORT=8790 \
    KEY_DB=/data/key.db

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force
COPY src ./src

# The account store lives on a volume, never in the image.
RUN mkdir -p /data && chown node:node /data
VOLUME /data
USER node

EXPOSE 8790
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:'+(process.env.PORT||8790)+'/api/health').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"]

CMD ["node", "src/server.ts"]

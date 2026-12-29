FROM node:24-slim AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci --no-audit --no-fund
COPY . .
# This image always runs server.mjs; docs and manifests prerendered at build must say so (WebSocket available).
ENV NEXT_TELEMETRY_DISABLED=1 WISP_SERVER=1
RUN npm run build

FROM node:24-slim
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000
COPY --from=build /app ./
RUN mkdir -p /app/data
EXPOSE 3000
CMD ["node", "server.mjs"]

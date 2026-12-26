FROM node:20-alpine AS dependencies

WORKDIR /app

COPY services/gateway/package*.json ./
RUN npm ci --omit=dev


FROM node:20-alpine

ENV NODE_ENV=production
ENV PORT=8080
ENV FRONTEND_DIR=/app/frontend

WORKDIR /app

COPY --from=dependencies /app/node_modules ./node_modules
COPY --chown=node:node services/gateway/src ./src
COPY --chown=node:node frontend ./frontend

USER node

EXPOSE 8080

CMD ["node", "src/index.js"]

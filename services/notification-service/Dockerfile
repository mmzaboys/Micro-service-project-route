FROM node:20-alpine AS dependencies

WORKDIR /app

COPY services/notification-service/package*.json ./
RUN npm ci --omit=dev


FROM node:20-alpine

RUN apk upgrade --no-cache && rm -rf /usr/local/lib/node_modules/npm

ENV NODE_ENV=production
ENV PORT=3004

WORKDIR /app

COPY --from=dependencies /app/node_modules ./node_modules
COPY --chown=node:node services/notification-service/src ./src


USER node

EXPOSE 3004

CMD ["node", "src/index.js"]

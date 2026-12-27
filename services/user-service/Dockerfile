FROM node:20-alpine AS dependencies

WORKDIR /app

COPY services/user-service/package*.json ./
RUN npm ci --omit=dev


FROM node:20-alpine

RUN apk upgrade --no-cache && rm -rf /usr/local/lib/node_modules/npm

ENV NODE_ENV=production
ENV PORT=3001

WORKDIR /app

COPY --from=dependencies /app/node_modules ./node_modules
COPY --chown=node:node services/user-service/src ./src


USER node

EXPOSE 3001

CMD ["node", "src/index.js"]

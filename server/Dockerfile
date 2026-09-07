# syntax=docker/dockerfile:1

FROM node:22-bookworm-slim
WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --omit=dev \
 && rm -f /usr/bin/apt /usr/bin/apt-get /usr/bin/apt-cache /usr/bin/dpkg \
    /usr/sbin/dpkg /bin/apt /bin/apt-get || true

COPY src ./src

ENV NODE_ENV=production
ENV PORT=4070
ENV GALLERY_DATA_DIR=/data/albums

RUN mkdir -p /data/albums && chown -R node:node /data /app
USER node
EXPOSE 4070
CMD ["node", "src/index.js"]

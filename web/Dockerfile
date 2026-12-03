FROM node:20-alpine AS build

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY . .

ARG APP_VERSION=1.0.0
ARG GIT_SHA=unknown
ARG BUILD_DATE=unknown
ARG IMAGE_TAG=local

RUN npm run build && \
    APP_VERSION="$APP_VERSION" \
    GIT_SHA="$GIT_SHA" \
    BUILD_DATE="$BUILD_DATE" \
    IMAGE_TAG="$IMAGE_TAG" \
    node -e 'const fs=require("node:fs"); const template=fs.readFileSync("version.json.template","utf8"); const output=template.replace(/\$\{([A-Z_]+)\}/g,(_,key)=>process.env[key] ?? "unknown"); fs.writeFileSync("dist/version.json",output);'

FROM nginx:1.27-alpine

COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html

EXPOSE 80
# Stage 1: Build Flutter Web (PWA)
FROM ghcr.io/cirruslabs/flutter:3.50.3 AS builder

WORKDIR /app
COPY pubspec.* ./
RUN flutter pub get

COPY . .
RUN flutter analyze --no-pub
RUN flutter build web --release --no-pub

# Stage 2: Serve PWA with Nginx + CORS Reverse Proxy
FROM nginx:1.27-alpine

ENV REDMINE_UPSTREAM=https://redmine.example.com

RUN apk add --no-cache gettext

COPY --from=builder /app/build/web /usr/share/nginx/html
COPY nginx.conf /etc/nginx/templates/default.conf.template

EXPOSE 80

CMD ["/bin/sh", "-c", "sed \"s|__REDMINE_UPSTREAM__|${REDMINE_UPSTREAM}|g\" /etc/nginx/templates/default.conf.template > /etc/nginx/conf.d/default.conf && exec nginx -g 'daemon off;'"]

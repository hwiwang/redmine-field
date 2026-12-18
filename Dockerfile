ARG NGINX_IMAGE=nginx:1.27-alpine
FROM ${NGINX_IMAGE}

ENV REDMINE_UPSTREAM=https://redmine.example.com
ENV ALLOWED_REDMINE_HOSTS=
ENV CORS_ALLOWED_ORIGINS=

COPY build/web /usr/share/nginx/html
COPY nginx.conf /etc/nginx/templates/default.conf.template
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

RUN sed -i 's/\r$//' /usr/local/bin/docker-entrypoint.sh && chmod +x /usr/local/bin/docker-entrypoint.sh

EXPOSE 80

CMD ["/usr/local/bin/docker-entrypoint.sh"]

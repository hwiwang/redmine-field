FROM nginx:1.27-alpine

ENV REDMINE_UPSTREAM=https://redmine.example.com

COPY build/web /usr/share/nginx/html
COPY nginx.conf /etc/nginx/templates/default.conf.template

EXPOSE 80

CMD ["/bin/sh", "-c", "sed \"s|__REDMINE_UPSTREAM__|${REDMINE_UPSTREAM}|g\" /etc/nginx/templates/default.conf.template > /tmp/default.conf && sed -i \"s|127.0.0.11 8.8.8.8|$(awk '/^nameserver/{print $2}' /etc/resolv.conf | tr '\n' ' ')|g\" /tmp/default.conf && mv /tmp/default.conf /etc/nginx/conf.d/default.conf && exec nginx -g 'daemon off;'"]

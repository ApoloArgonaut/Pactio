# ==============================================================================
# PACTIO - PRODUCTION DOCKERFILE (MULTI-STAGE)
# Lightweight, secure, reproducible static bundle with Alpine Nginx
# ==============================================================================

# ---- Stage 1: Build Application ----
FROM node:20-alpine AS builder

WORKDIR /app

# Install build dependencies
COPY package*.json ./
RUN npm ci

# Copy source code and build production assets
COPY . .
RUN npm run build && npx vite build

# ---- Stage 2: Production Nginx Server ----
FROM nginx:1.27-alpine AS runner

# Remove default nginx static assets
RUN rm -rf /usr/share/nginx/html/*

# Copy built assets from builder
COPY --from=builder /app/dist /usr/share/nginx/html

# Copy custom Nginx configuration for SPA routing & gzip
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Run as the unprivileged user that the base image already provides.
# nginx:alpine ships an `nginx` user; binding to :80 needs CAP_NET_BIND_SERVICE,
# so the container keeps that one capability and drops the rest.
RUN chown -R nginx:nginx /usr/share/nginx/html \
    && chown -R nginx:nginx /var/cache/nginx \
    && chown -R nginx:nginx /var/log/nginx \
    && sed -i 's|^pid .*|pid /tmp/nginx.pid;|' /etc/nginx/nginx.conf

USER nginx

# Expose HTTP port
EXPOSE 80

# Run nginx in foreground
CMD ["nginx", "-g", "daemon off;"]

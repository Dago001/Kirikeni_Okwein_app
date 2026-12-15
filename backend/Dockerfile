FROM node:22-alpine

WORKDIR /app

# Copy bundled app content & assets so /api/admin/catalog and /bundled/* work in production
COPY assets/content/content.json ./assets/content/content.json
COPY assets/audio ./assets/audio
COPY assets/images ./assets/images

# Copy backend application
COPY backend ./backend

WORKDIR /app/backend
ENV PORT=8787
EXPOSE 8787

CMD ["node", "src/server.js"]

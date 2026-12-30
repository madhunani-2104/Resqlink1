# ResQ - Production Deployment Guide

This document covers containerizing and deploying the ResQ Central Cloud Backend and Flutter Web Client to cloud platforms (AWS, DigitalOcean, Docker, or Vercel/Render).

---

## 1. Dockerizing Backend

Create `backend/Dockerfile`:

```dockerfile
FROM node:20-alpine

WORKDIR /app

COPY package*.json ./
RUN npm ci --only=production

COPY . .

EXPOSE 5000

CMD ["node", "server.js"]
```

### Docker Compose Configuration (`docker-compose.yml`)

```yaml
version: '3.8'

services:
  mongodb:
    image: mongo:6.0
    container_name: resq_mongo
    restart: always
    ports:
      - "27017:27017"
    volumes:
      - mongo_data:/data/db

  backend:
    build: ./backend
    container_name: resq_backend
    restart: always
    ports:
      - "5000:5000"
    environment:
      - PORT=5000
      - NODE_ENV=production
      - MONGO_URI=${MONGO_URI}
      - JWT_SECRET=${JWT_SECRET}
      - CLIENT_URL=${CLIENT_URL}
    depends_on:
      - mongodb

volumes:
  mongo_data:
```

### Running with Docker Compose:
```bash
docker-compose up -d --build
```

---

## 2. Building & Hosting Flutter Web

1. Compile production web bundle:
   ```bash
   cd resq_app
   flutter build web --release
   ```

2. Output files will be generated in `resq_app/build/web/`.
3. Host on NGINX, Firebase Hosting, or Vercel.

### Sample NGINX Web Server Configuration:

```nginx
server {
    listen 80;
    server_name resq.disaster-response.org;

    location / {
        root /var/www/resq_app/build/web;
        index index.html;
        try_files $uri $uri/ /index.html;
    }

    location /api {
        proxy_pass http://127.0.0.1:5000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_cache_bypass $http_upgrade;
    }
}
```

## Render deployment

The repository does not include a Render Blueprint. Configure the existing
backend Web Service in the Render dashboard:

- Root directory: `backend`
- Build command: `npm ci`
- Start command: `npm start`
- Health check path: `/api/health`
- Add `NODE_ENV=production`, `MONGO_URI`, `JWT_SECRET`, `JWT_EXPIRE=30d`,
  `CLIENT_URL`, `RESCUE_TEAM_ACCESS_CODE`, and `ADMIN_ACCESS_CODE`.
- For recovery email, configure `RESEND_API_KEY` and `RESEND_FROM_EMAIL`.
- For cloud SMS, configure `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, and
  either `TWILIO_FROM_NUMBER` or `TWILIO_MESSAGING_SERVICE_SID`.
- If users exchange uploaded chat images or audio, attach a Render persistent
  disk mounted at `/var/data` and set `UPLOADS_DIR=/var/data/uploads`. Each file
  is limited to 5 MB. Render's default filesystem is ephemeral; without a
  persistent disk, uploaded files can disappear after a restart or redeploy.

Use the MongoDB Atlas connection string in `MONGO_URI`, allow the Render
service's outbound access in Atlas Network Access, and create a database user
with only the required database permissions. Generate a new `JWT_SECRET`; never
copy the placeholder from documentation or reuse a committed value.

Set `CLIENT_URL` to the exact HTTPS origin(s) serving Flutter Web, separated
with commas and without paths. Native Android requests do not send browser CORS
origins. CORS is not an authentication mechanism.

Resend requires a verified sending domain. Twilio must have Indian SMS enabled,
an eligible sender or messaging service, and any required Indian DLT/template
registration. Twilio acceptance means the provider accepted the message; it
does not guarantee carrier delivery. Inspect provider delivery logs for final
delivery status.

Password recovery issues a single-use six-digit OTP that expires after five
minutes, enforces a 60-second resend cooldown, and limits verification attempts.
The API acknowledges a recovery request generically to avoid account
enumeration; that acknowledgement does not confirm that a provider delivered
the OTP. Verify provider logs before claiming delivery.

Build Flutter Web with:

```bash
cd resq_app
flutter pub get
flutter build web --release --no-wasm-dry-run --dart-define=API_BASE_URL=https://resq-backend-zgnr.onrender.com/api
```

For Android:

```bash
cd resq_app
flutter pub get
flutter build apk --release --dart-define=API_BASE_URL=https://resq-backend-zgnr.onrender.com/api
```

Replace the API URL if the Render service domain changes. Do not put provider
credentials in Flutter build arguments or frontend assets. Deploy the build
artifact to the existing frontend host over HTTPS, then verify `/api/health`,
browser CORS preflight, and provider logs.

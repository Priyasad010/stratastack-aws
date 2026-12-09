#!/bin/bash
set -euxo pipefail
exec > >(tee /var/log/user-data.log) 2>&1

dnf install -y nodejs20 nodejs20-npm git
# AL2023 ships these as node-20 / npm-20 alternatives; make sure plain `node`/`npm` resolve.
command -v node >/dev/null || alternatives --set node /usr/bin/node-20 || true
npm install -g pm2

rm -rf /opt/app-src
git clone --depth 1 --branch "${branch}" "${repo_url}" /opt/app-src
cd /opt/app-src/app
npm ci --omit=dev || npm install --omit=dev

cat > /opt/app-src/app/.env <<'ENVEOF'
PORT=3000
DB_HOST=${db_host}
DB_PORT=${db_port}
DB_USER=${db_user}
DB_PASSWORD=${db_password}
DB_NAME=${db_name}
DB_SSL=true
ENVEOF
chmod 600 /opt/app-src/app/.env

pm2 start server.js --name stratastack-app
pm2 startup systemd -u root --hp /root
pm2 save

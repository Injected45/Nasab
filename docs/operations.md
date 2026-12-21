# Nasab Baraas — Operations Runbook

How to deploy, run, back up and restore the production system. Each step has a command that proves it worked.

## Architecture

- **API:** Laravel 12 (`backend/`) behind Nginx and PHP-FPM, over HTTPS. Base URL `https://api.<domain>/api/v1`.
- **Database:** MySQL 8.0, charset `utf8mb4`, collation `utf8mb4_unicode_ci`.
- **Queue:** the database driver, one Supervisor worker. It builds exports.
- **Files:** narration audio and source pictures (`persons/{id}/images`) on the private `narrations` disk, local or S3-compatible. It is only ever served through 30-minute signed URLs, or to a signed-in app, which keeps a copy on the phone for use without internet.
- **App:** Flutter (`nasab_app/`), built with `--dart-define=API_BASE_URL=...`.

## 1. Server setup (Ubuntu LTS)

```bash
sudo apt install nginx mysql-server php8.3-fpm php8.3-{mysql,mbstring,intl,xml,zip,curl,bcmath} supervisor certbot python3-certbot-nginx rclone
```

Create a database and a dedicated user. Never use root.

```sql
CREATE DATABASE nasab CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER 'nasab'@'localhost' IDENTIFIED BY '<strong password>';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX, DROP, REFERENCES, LOCK TABLES ON nasab.* TO 'nasab'@'localhost';
```

**Verify:** `mysql -u nasab -p -e "SELECT @@character_set_database, @@collation_database" nasab` prints `utf8mb4  utf8mb4_unicode_ci`.

## 2. Deploy the API

```bash
cd /var/www/nasab && git pull
cd backend
composer install --no-dev --optimize-autoloader
cp .env.example .env   # first deploy only, then edit it:
#   APP_ENV=production  APP_DEBUG=false  APP_URL=https://api.<domain>
#   DB_DATABASE=nasab   DB_USERNAME=nasab  DB_PASSWORD=...
#   CORS_ALLOWED_ORIGINS=https://<web app origin, if any>
php artisan key:generate          # first deploy only
php artisan migrate --force
php artisan config:cache && php artisan route:cache
sudo chown -R www-data:www-data storage bootstrap/cache
```

- **Nginx:** copy `deploy/nginx.conf` to `/etc/nginx/sites-available/nasab`, set the domain, enable it, then run `certbot --nginx -d api.<domain>`.
- **Queue:** copy `deploy/supervisor-queue.conf` to `/etc/supervisor/conf.d/`, then run `supervisorctl reread && supervisorctl update`.
- **Scheduler** (runs `exports:prune` hourly, and `sanctum:prune-expired` and the cleanup of old idempotency keys daily): add `* * * * * cd /var/www/nasab/backend && php artisan schedule:run >> /dev/null 2>&1` to the www-data crontab.

**Verify:**
- `curl https://api.<domain>/api/v1/health` returns `{"status":"ok"}`.
- `curl -I http://api.<domain>` returns a `301` to https.
- `curl https://api.<domain>/.env` returns `403`.
- `supervisorctl status nasab-queue:*` shows `RUNNING`.

## 3. First data and first admin

The family tree lives in `backend/database/data/prophet_family.json` (250 persons, 25 marriages). Load it once, into the empty production database:

```bash
php artisan nasab:import-json database/data/prophet_family.json
# → Imported 250 persons and 25 marriages (original ids kept).
php artisan nasab:create-admin "اسم المدير" 09XXXXXXXX     # signs in with a code sent on WhatsApp
```

Sign-in is by phone and a code sent on WhatsApp from the company number. Put the gateway in `.env` (`WHATSAPP_URL`, `WHATSAPP_TOKEN`, `WHATSAPP_SESSION_ID`; see `.env.example`). When WhatsApp cannot deliver, `php artisan nasab:login-code 09XXXXXXXX` prints a code valid for 10 minutes and lifts a lockout. `NASAB_PASSWORD_LOGIN=true` opens the old password route; leave it off in production.

- **All or nothing:** the importer validates every link and checks for cycles before it writes anything, so a bad file changes nothing.
- **Never seed production:** do **not** run `db:seed` there. It creates development accounts that all use the password `password`.
- **Other devices:** data that people entered on a phone running the old offline app is exported from that app as JSON and imported the same way. IDs are remapped automatically when the tree isn't empty.

**Verify:** log in from the app with the admin phone. The dashboard shows 250 persons.

## 4. Accounts

There are no public sign-ups. The super admin registers each subscriber in **الإدارة → إدارة المستخدمين → تسجيل مشترك**: his name in the tree, his WhatsApp number, how far up his line he sees («يرى نسبه حتى»: one of his ancestors up to كعب, himself alone, or the whole tree) and whether he adds in his own descendants. A number not registered there gets no code.

| Role | Can |
|---|---|
| `super_admin` («الإدارة العليا») | everything: approve, merge, edit locked ancestors, users, privacy |
| `branch_supervisor` («يضيف مباشرة») | add and edit directly in his own branch (himself and his descendants) |
| `member` («يضيف بموافقة الإدارة») | propose additions and edits in his own branch, for review |
| `viewer` («عرض فقط») | view only |

Changing what an account sees or does, or deactivating it, signs it out on every device at once.

## 5. Backups (nightly) and restore drill

`deploy/backup.sh` dumps MySQL with `--single-transaction`, archives the narration audio and source pictures, copies both off-site with rclone, and keeps 30 days.

```bash
# ~/.my.cnf (chmod 600) for the backup user:
# [mysqldump]
# user=nasab
# password=...
BACKUP_REMOTE=b2:nasab-backups ./deploy/backup.sh   # run once by hand first
crontab -e   # 15 2 * * *  BACKUP_REMOTE=b2:nasab-backups /var/www/nasab/backend/deploy/backup.sh
```

**Restore drill.** Do this before launch, then every quarter:

```bash
rclone copy b2:nasab-backups/db-<date>.sql.gz /tmp/
mysql -e "CREATE DATABASE nasab_restore CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
gunzip -c /tmp/db-<date>.sql.gz | mysql nasab_restore
mysql -e "SELECT COUNT(*) FROM persons" nasab_restore   # must match production
mysql -e "DROP DATABASE nasab_restore"
```

## 6. Monitoring

- **Uptime:** an external check on `GET /api/v1/health` every minute, alerting by SMS or e-mail.
- **Logs:** set `LOG_CHANNEL=daily` in `.env`. Errors go to `storage/logs/laravel-*.log`; review them weekly.
- **Error tracking (recommended):** Sentry. Run `composer require sentry/sentry-laravel` and set `SENTRY_LARAVEL_DSN`. In the app, add `sentry_flutter` and wrap `main()`. Neither is installed yet, because both need a Sentry account and DSN.

## 7. Releasing the app

See `docs/release.md`.

## 8. Privacy

- **What's private:** phone numbers and living persons' current place. Members can see them only when the super admin turns off «إخفاء الهواتف…» under الإدارة → الخصوصية.
- **Where it's enforced:** on the server, in every response, search, snapshot and export. The app only displays what it receives.
- **On the phones:** the app keeps what its account may see, for use without internet. Phone numbers, national ids and accounts are kept encrypted, and nothing goes into the phone's backups. Signing out deletes it all from the phone, except changes that were not sent yet.
- **A lost phone:** disable its account under «إدارة المستخدمين». The app signs out and deletes its data the next time it reaches the server.
- **Removal requests:** if a living relative asks for their phone or address to be removed, an admin edits the person and clears those fields. The audit log records who did it and when.
- **Audit log:** every change keeps who, when, and the before and after values. Passwords are never logged.

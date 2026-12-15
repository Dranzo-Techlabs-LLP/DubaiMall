#!/usr/bin/env bash
# Dubai Mall Edakkara: start fresh. Deletes every voucher, coupon and QR customer entry from the
# voucher desk server. Run it in the WHM terminal (as root):
#
#   bash clear-coupons.sh --user dubaimalldranzo
#
# Keeps: all logins and passwords, access rights, shop codes, QR codes and sponsors.
# It shows what is there, asks you to type CLEAR, and saves a backup in ~/backups first.
set -euo pipefail

die() { printf '\n\033[31mError: %s\033[0m\n' "$*" >&2; exit 1; }

CP_USER=""
while [ $# -gt 0 ]; do
  case "$1" in
    --user) CP_USER="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
    *) die "Usage: bash clear-coupons.sh --user <cpanel-user>" ;;
  esac
done
[ -n "$CP_USER" ] || die "Usage: bash clear-coupons.sh --user <cpanel-user>"

if [ -n "${DME_HOME_OVERRIDE:-}" ]; then
  HOME_DIR="$DME_HOME_OVERRIDE" # for testing the script away from cPanel
else
  HOME_DIR="$(getent passwd "$CP_USER" | cut -d: -f6 || true)"
fi
[ -n "$HOME_DIR" ] && [ -d "$HOME_DIR" ] || die "cPanel user '$CP_USER' not found."
APP="$HOME_DIR/coupon-server"
[ -d "$APP/data" ] || die "No voucher desk data found in $APP/data."

# Files must belong to the cPanel user, not root, or the server can't write to them.
own() { if [ "$(id -u)" -eq 0 ]; then chown -R "$CP_USER:$CP_USER" "$@"; fi; }

# Newest Node.js on the server (CloudLinux or EasyApache), as in deploy.sh.
NODE_BIN="$(ls -d /opt/alt/alt-nodejs*/root/usr/bin/node /opt/cpanel/ea-nodejs*/bin/node 2>/dev/null | sort -V | tail -n 1 || true)"
[ -n "$NODE_BIN" ] || NODE_BIN="$(command -v node || true)"
[ -n "$NODE_BIN" ] || die "Node.js not found."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat >"$WORK/clear.mjs" <<'EOF'
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync } from 'node:fs'
import { join } from 'node:path'

const [action, data, backup] = process.argv.slice(2)
const COLS = ['issues', 'entries'] // vouchers and QR customer entries; every other collection is kept
const dbFile = join(data, 'coupons.db')
const jsonIn = (dir) => (existsSync(dir) ? readdirSync(dir).filter((n) => n.endsWith('.json')) : [])

// The server keeps its data in SQLite, or in files on older Node.js versions. Handle whichever is there.
let db
if (existsSync(dbFile)) {
  const sqlite = await import('node:sqlite').catch(() => null)
  if (!sqlite) throw new Error(`Node ${process.version} can't open coupons.db; Node.js 22.13 or newer is needed`)
  db = new sqlite.DatabaseSync(dbFile)
  db.exec('pragma busy_timeout = 10000')
}
const load = (col) => [
  ...(db ? db.prepare('select data from docs where col = ?').all(col).map((r) => JSON.parse(r.data)) : []),
  ...jsonIn(join(data, 'docs', col)).map((n) => JSON.parse(readFileSync(join(data, 'docs', col, n), 'utf8'))),
]
const images = () => (db ? db.prepare('select count(*) n from coupons').get().n : 0) + jsonIn(join(data, 'coupons')).length

if (action === 'show') {
  const issues = load('issues')
  const shops = new Map()
  for (const i of issues) {
    const s = shops.get(i.shopId) ?? { customers: 0, vouchers: 0, first: i.createdAt, last: i.createdAt }
    s.customers++
    s.vouchers += i.codes.length
    if (i.createdAt < s.first) s.first = i.createdAt
    if (i.createdAt > s.last) s.last = i.createdAt
    shops.set(i.shopId, s)
  }
  console.log('\nWill be DELETED:')
  console.log(`  customer records     ${issues.length}`)
  console.log(`  voucher codes        ${issues.reduce((n, i) => n + i.codes.length, 0)}`)
  console.log(`  coupon images        ${images()}`)
  console.log(`  QR customer entries  ${load('entries').length}`)
  for (const [id, s] of [...shops].sort()) {
    console.log(`    ${id}: ${s.customers} customer(s), ${s.vouchers} voucher(s), ${s.first.slice(0, 10)} to ${s.last.slice(0, 10)}`)
  }
  console.log('\nWill be kept:')
  console.log(`  logins ${load('users').length}, shop codes/QRs ${load('shopSettings').length}, shops with sponsors ${load('sponsors').length}`)
}

if (action === 'clear') {
  mkdirSync(backup, { recursive: true, mode: 0o700 })
  if (db) db.prepare('vacuum into ?').run(join(backup, 'coupons.db')) // a complete copy, even while the server runs
  for (const dir of ['docs', 'coupons']) if (existsSync(join(data, dir))) cpSync(join(data, dir), join(backup, dir), { recursive: true })

  if (db) {
    db.exec('begin immediate')
    try {
      for (const col of COLS) db.prepare('delete from docs where col = ?').run(col)
      db.exec('delete from coupons')
      db.exec('commit')
    } catch (err) {
      db.exec('rollback')
      throw err
    }
  }
  for (const col of COLS) rmSync(join(data, 'docs', col), { recursive: true, force: true })
  rmSync(join(data, 'coupons'), { recursive: true, force: true })

  const left = load('issues').length + load('entries').length + images()
  if (left) throw new Error(`${left} record(s) are still there`)
}
db?.close()
EOF
run() { "$NODE_BIN" --no-warnings "$WORK/clear.mjs" "$@"; }

run show "$APP/data"

printf '\nCustomers who already have a coupon link will see "Coupon not found", and their codes\nleave the lucky draw.\n'
read -r -p $'\nType CLEAR to delete, or anything else to stop: ' ANSWER
[ "$ANSWER" = "CLEAR" ] || { echo "Stopped. Nothing was changed."; exit 0; }

BACKUP="$HOME_DIR/backups/coupon-data-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$HOME_DIR/backups"
run clear "$APP/data" "$BACKUP"
chmod -R go-rwx "$BACKUP" # customer names and phone numbers
own "$APP/data" "$BACKUP"

# The running server still has the old vouchers in memory: restart it, then wake it up.
mkdir -p "$APP/tmp"
touch "$APP/tmp/restart.txt"
own "$APP/tmp"
if command -v cloudlinux-selector >/dev/null; then
  cloudlinux-selector restart --json --interpreter nodejs --user "$CP_USER" --app-root coupon-server >/dev/null 2>&1 || true
fi
PUBLIC_URL="$(sed -n 's/^PUBLIC_URL=//p' "$APP/.env" 2>/dev/null | head -n 1 || true)"
HEALTH="not checked"
if [ -n "$PUBLIC_URL" ]; then
  HEALTH="not answering yet; open $PUBLIC_URL/healthz in a minute"
  for _ in 1 2 3 4 5; do
    if curl -s -m 10 "$PUBLIC_URL/healthz" | grep -q '"ok":true'; then HEALTH="running"; break; fi
    sleep 3
  done
fi

printf '\n\033[1;32mCleared. The voucher desk starts from zero.\033[0m\n'
printf '  Backup:  %s\n' "$BACKUP"
printf '  Server:  %s\n' "$HEALTH"
run show "$APP/data"

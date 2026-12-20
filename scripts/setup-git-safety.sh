#!/bin/zsh
# Run once after cloning: ./scripts/setup-git-safety.sh
#
# 1. Writes the ignore rules into .git/info/exclude. It works like .gitignore,
#    but stays on this machine and is never committed or pushed.
# 2. Installs a pre-commit hook that refuses to commit secrets
#    (.env, OAuth/credential JSON, keys) and refuses to commit .gitignore.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

cat > .git/info/exclude <<'EOF'
# --- Task Tracker: local ignore rules (not committed) ---
# Secrets: never commit these
.env
.env.*
*.env
client_secret*.json
*oauth*.json
*credentials*.json
*token*.json
*.pem
*.p12
*.key
# Ignore files stay local too
.gitignore
# Build output and editor/OS clutter
.build/
build/
.swiftpm/
*.xcodeproj/
xcuserdata/
DerivedData/
.DS_Store
EOF

cat > .git/hooks/pre-commit <<'EOF'
#!/bin/sh
# Blocks secrets and .gitignore from ever being committed.
blocked=$(git diff --cached --name-only --diff-filter=ACMR | grep -Ei '(^|/)(\.env($|\.)|[^/]*\.env$|client_secret[^/]*\.json$|[^/]*oauth[^/]*\.json$|[^/]*credentials[^/]*\.json$|[^/]*token[^/]*\.json$|[^/]*\.(pem|p12|key)$|\.gitignore$)')
if [ -n "$blocked" ]; then
  echo "Commit ditolak: file ini tidak boleh masuk Git:"
  echo "$blocked" | sed 's/^/  - /'
  echo "Keluarkan dari staging: git restore --staged <file>"
  exit 1
fi
if git diff --cached -U0 | grep -Eq '^\+.*(GOCSPX-[A-Za-z0-9_-]{10,}|1//0[A-Za-z0-9_-]{20,}|ya29\.[A-Za-z0-9_-]{20,})'; then
  echo "Commit ditolak: ada yang mirip Google client secret / token di perubahan."
  exit 1
fi
exit 0
EOF
chmod +x .git/hooks/pre-commit

echo "Git safety aktif: .git/info/exclude + pre-commit hook terpasang."

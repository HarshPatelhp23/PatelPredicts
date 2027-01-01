#!/usr/bin/env bash
# Render build command: bash bin/render-build.sh
set -o errexit
set -o pipefail

# stop early with a clear message if a setting is missing
missing=""
[ -n "$DATABASE_URL" ] || missing="$missing DATABASE_URL"
# [ -n "$REDIS_URL" ] || missing="$missing REDIS_URL"
[ -n "$RAILS_MASTER_KEY" ] || missing="$missing RAILS_MASTER_KEY"
if [ -n "$missing" ]; then
  echo "Add these environment variables on Render, then deploy again:$missing"
  exit 1
fi

bundle install
if [ -f package.json ]; then yarn install; fi
bundle exec rails assets:precompile
bundle exec rails assets:clean
bundle exec rails db:migrate
# bundle exec rails db:seed

mkdir -p tmp/pids

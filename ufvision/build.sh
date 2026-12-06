#!/usr/bin/env bash
set -o errexit

mix deps.get --only prod
MIX_ENV=prod mix compile
MIX_ENV=prod mix assets.deploy
MIX_ENV=prod mix ecto.migrate
# Cria o primeiro capitão a partir de ADMIN_EMAIL/ADMIN_PASSWORD (não faz nada sem elas
# ou se a conta já existe). Ver Ufvision.Release.seed_admin/0.
MIX_ENV=prod mix run --no-start -e "Ufvision.Release.seed_admin()"
MIX_ENV=prod mix release --overwrite

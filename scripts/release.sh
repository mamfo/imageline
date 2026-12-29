#!/bin/bash
# Bumps the app version, commits, tags and pushes so GitHub Actions can build
# the universal app and publish a GitHub Release with the download asset.
#
# Usage:
#   ./scripts/release.sh 1.1.0
#
# Before running, update CHANGELOG.md and commit (or include it in your last
# commit). The working tree must be clean.
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${1:-}"

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Uso: ./scripts/release.sh <versão>    (ex.: ./scripts/release.sh 1.1.0)"
    exit 1
fi

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "Erro: esta pasta não é um repositório Git."
    exit 1
fi

if ! git remote get-url origin >/dev/null 2>&1; then
    echo "Erro: o remoto 'origin' não está configurado."
    exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
    echo "Erro: existem alterações por confirmar. Faça commit antes de publicar."
    git status --short
    exit 1
fi

TAG="v$VERSION"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    echo "Erro: a tag $TAG já existe."
    exit 1
fi

PLIST="Resources/Info.plist"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
NEXT_BUILD=$((BUILD + 1))

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEXT_BUILD" "$PLIST"

git add "$PLIST"
git commit -m "Release $TAG"
git tag -a "$TAG" -m "Imageline $TAG"
git push origin main
git push origin "$TAG"

echo ""
echo "Tag $TAG enviada para o GitHub."
echo "O workflow 'Release' vai agora compilar a app universal, correr as verificações e publicar a release."
echo "Acompanhe em: $(gh repo view --json url --jq .url 2>/dev/null || echo 'https://github.com')/actions"

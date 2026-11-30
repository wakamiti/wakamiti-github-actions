#!/bin/sh

GITEA="/usr/local/bin/gitea"
APP_INI="/data/gitea/conf/app.ini"
REPOS_DIR=/data/git/repositories

# List repos
repos=$(find ${REPOS_DIR}/${USERNAME} -type d -name '*.git' | sed "s|.*/${USERNAME}/||" | sed 's|.git$||')
for repo in $repos; do
  printf "Deleting repo: %s/%s..." "${USERNAME}" "${repo}"
  if curl -sf -o /dev/null -u $USERNAME:$PASSWORD -X DELETE "${GITEA__server__ROOT_URL}/api/v1/repos/${USERNAME}/${repo}"; then
    printf "\rDeleting repo: %s/%s. ✅\n" "${USERNAME}" "${repo}"
  else
    printf "\rDeleting repo: %s/%s. ❌\n" "${USERNAME}" "${repo}"
  fi
done

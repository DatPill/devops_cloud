#!/bin/bash
# Контейнер Ubuntu 24.04 (bash 5.2) для проверки manage-jmix-bookstore.sh.
# SSH-ключи и профиль yc лежат в docker-томах и переживают пересоздание контейнера.

NAME=hw2
DIR="$(cd "$(dirname "$0")" && pwd)"

if ! docker container inspect "$NAME" > /dev/null 2>&1
then
    docker run -d --name "$NAME" \
        -v "$DIR":/devops -w /devops \
        -v hw2-ssh:/root/.ssh \
        -v hw2-yc:/root/.config/yandex-cloud \
        ubuntu:24.04 sleep infinity > /dev/null

    # первичная настройка: утилиты и Yandex Cloud CLI (профиль хранится в томе)
    docker exec "$NAME" bash -c '
        set -e
        apt-get update -qq
        apt-get install -y -qq curl openssh-client lsb-release ca-certificates less > /dev/null
        curl -sSL https://storage.yandexcloud.net/yandexcloud-yc/install.sh \
            | bash -s -- -a -i /root/yandex-cloud
        ln -sf /root/yandex-cloud/bin/yc /usr/local/bin/yc
    '
fi

if [[ "$(docker container inspect -f '{{.State.Running}}' "$NAME")" != "true" ]]
then
    docker start "$NAME" > /dev/null
fi

docker exec -it "$NAME" bash

#!/usr/bin/env bash
#
# Управление инфраструктурой Jmix Bookstore в Yandex Cloud через yc CLI.
# Использование: ./manage-jmix-bookstore.sh create|delete

set -Eeuo pipefail

# ---------- Константы ----------
PREFIX="ipiris20"
ZONE="ru-central1-d"
SUBNET_RANGE="192.168.10.0/24"

NETWORK="${PREFIX}-network"
SUBNET="${PREFIX}-subnet"
VM="${PREFIX}-docker-engine"
DISK="${PREFIX}-docker-engine-boot-disk"
SSH_KEY="$HOME/.ssh/${PREFIX}-docker-engine"
SSH_USER="yc-user"

COMPOSE_FILE=""
RESULT=()

# ---------- Вспомогательные функции ----------
usage() {
    cat <<EOF
Использование: $0 <режим>

Режимы:
  create   создать сеть, подсеть и ВМ с Jmix Bookstore + PostgreSQL
  delete   удалить ВМ, диск, подсеть и сеть
EOF
}

log() { echo "==> $*"; }

die() {
    echo "Ошибка: $*" >&2
    exit 1
}

cleanup() {
    [[ -n "$COMPOSE_FILE" ]] && rm -f "$COMPOSE_FILE"
    return 0
}
trap cleanup EXIT
trap 'die "команда завершилась с ошибкой (строка $LINENO)"' ERR

# exists "<группа команд yc>" <имя>: 0 — есть, 1 — нет; любая иная ошибка CLI — аварийный выход
exists() {
    local out rc=0
    # shellcheck disable=SC2086  # $1 — составная команда yc, нужно разбиение на слова
    out=$(yc $1 get --name "$2" 2>&1) || rc=$?
    ((rc == 0)) && return 0
    ((rc == 127)) && die "команда yc не найдена: установите и настройте Yandex Cloud CLI"
    if grep -qi 'not found' <<<"$out"; then
        return 1
    fi
    die "не удалось проверить ресурс $2: $out"
}

print_summary() {
    echo
    echo "Итог:"
    printf '  - %s\n' "${RESULT[@]}"
}

# ---------- create ----------
write_compose() {
    COMPOSE_FILE="$(mktemp)"
    cat >"$COMPOSE_FILE" <<'EOF'
version: "3.7"
services:
  postgres:
    image: postgres:15
    restart: always
    environment:
      POSTGRES_USER: root
      POSTGRES_PASSWORD: root
      POSTGRES_DB: bookstore
  app:
    image: jmix/jmix-bookstore
    restart: always
    depends_on:
      - postgres
    environment:
      MAIN_DATASOURCE_URL: jdbc:postgresql://postgres/bookstore
    ports:
      - "8080:8080"
EOF
}

check_keys() {
    local missing=()
    [[ -f "$SSH_KEY" ]] || missing+=("$SSH_KEY")
    [[ -f "$SSH_KEY.pub" ]] || missing+=("$SSH_KEY.pub")
    if ((${#missing[@]} > 0)); then
        echo "Ошибка: не найдены файлы SSH-ключа:" >&2
        printf '  %s\n' "${missing[@]}" >&2
        exit 1
    fi
}

# yc использует составные команды («vpc network»), поэтому exists принимает их строкой
ensure_network() {
    if exists "vpc network" "$NETWORK"; then
        RESULT+=("сеть $NETWORK: уже существует")
        return
    fi
    log "Создаю сеть $NETWORK"
    yc vpc network create --name "$NETWORK" >/dev/null
    RESULT+=("сеть $NETWORK: создана")
}

ensure_subnet() {
    if exists "vpc subnet" "$SUBNET"; then
        RESULT+=("подсеть $SUBNET: уже существует")
        return
    fi
    log "Создаю подсеть $SUBNET"
    yc vpc subnet create --name "$SUBNET" --network-name "$NETWORK" \
        --zone "$ZONE" --range "$SUBNET_RANGE" >/dev/null
    RESULT+=("подсеть $SUBNET: создана")
}

ensure_vm() {
    if exists "compute instance" "$VM"; then
        RESULT+=("ВМ $VM: уже существует (диск $DISK входит в неё)")
        return
    fi
    write_compose
    log "Создаю ВМ $VM (несколько минут)"
    yc compute instance create-with-container \
        --name "$VM" \
        --hostname "$VM" \
        --zone "$ZONE" \
        --platform standard-v3 \
        --cores 2 \
        --memory 8 \
        --core-fraction 20 \
        --preemptible \
        --create-boot-disk "name=$DISK,size=25,type=network-ssd,auto-delete=true" \
        --network-interface "subnet-name=$SUBNET,nat-ip-version=ipv4" \
        --ssh-key "$SSH_KEY.pub" \
        --docker-compose-file "$COMPOSE_FILE" >/dev/null
    RESULT+=("ВМ $VM: создана" "диск $DISK: создан вместе с ВМ")
}

public_ip() {
    local json nat
    json=$(yc compute instance get --name "$VM" --format json | tr -d ' \n')
    nat=$(grep -o '"one_to_one_nat":{[^}]*}' <<<"$json" || true)
    grep -o '"address":"[0-9.]*"' <<<"$nat" | grep -o '[0-9.]*[0-9]' || true
}

do_create() {
    check_keys
    ensure_network
    ensure_subnet
    ensure_vm

    local ip
    ip=$(public_ip)
    [[ -n "$ip" ]] || die "не удалось получить публичный IP ВМ $VM"

    print_summary
    echo
    echo "ssh -i ~/.ssh/${PREFIX}-docker-engine ${SSH_USER}@${ip}"
    echo "http://${ip}:8080"
    echo
    echo "Приложение запускается несколько минут — если страница не открылась, повторите позже."
}

# ---------- delete ----------
do_delete() {
    if exists "compute instance" "$VM"; then
        log "Удаляю ВМ $VM"
        yc compute instance delete --name "$VM" >/dev/null
        RESULT+=("ВМ $VM: удалена")
    else
        RESULT+=("ВМ $VM: не найдена")
    fi

    if exists "compute disk" "$DISK"; then
        log "Удаляю диск $DISK"
        yc compute disk delete --name "$DISK" >/dev/null
        RESULT+=("диск $DISK: удалён")
    else
        RESULT+=("диск $DISK: не найден (удалён вместе с ВМ или не создавался)")
    fi

    if exists "vpc subnet" "$SUBNET"; then
        log "Удаляю подсеть $SUBNET"
        yc vpc subnet delete --name "$SUBNET" >/dev/null
        RESULT+=("подсеть $SUBNET: удалена")
    else
        RESULT+=("подсеть $SUBNET: не найдена")
    fi

    if exists "vpc network" "$NETWORK"; then
        log "Удаляю сеть $NETWORK"
        yc vpc network delete --name "$NETWORK" >/dev/null
        RESULT+=("сеть $NETWORK: удалена")
    else
        RESULT+=("сеть $NETWORK: не найдена")
    fi

    print_summary
}

# ---------- main ----------
if (($# != 1)); then
    usage
    exit 1
fi

case "$1" in
    create) do_create ;;
    delete) do_delete ;;
    *)
        usage
        exit 1
        ;;
esac

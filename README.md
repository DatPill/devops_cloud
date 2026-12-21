# Облачный сервер (сценарий)

Bash-сценарий `manage-jmix-bookstore.sh` создаёт и удаляет в Yandex Cloud инфраструктуру для веб-приложения Jmix Bookstore и PostgreSQL. Управление облаком — только через `yc` CLI.

## Что создаётся

| Ресурс | Имя |
|---|---|
| Сеть | `ipiris20-network` |
| Подсеть (`ru-central1-d`, `192.168.10.0/24`) | `ipiris20-subnet` |
| ВМ (standard-v3, 2 vCPU, 20%, 8 ГБ, прерываемая) | `ipiris20-docker-engine` |
| Загрузочный диск (network-ssd, 25 ГБ) | `ipiris20-docker-engine-boot-disk` |

На ВМ запускаются два контейнера через docker-compose в метаданных: `postgres:15` и `jmix/jmix-bookstore` (порт 8080).

## Подготовка

```bash
./run-container.sh                      # Ubuntu 24.04 в Docker, ставит yc
yc init                                 # внутри контейнера, каталог ipiris20
ssh-keygen -t ed25519 -f ~/.ssh/ipiris20-docker-engine -N ""
```

## Использование

```bash
./manage-jmix-bookstore.sh create   # создать (повторный запуск пропускает существующее)
./manage-jmix-bookstore.sh delete   # удалить в обратном порядке (повторный запуск безопасен)
```

В конце `create` выводит строку SSH и URL `http://<IP>:8080`. Приложение стартует несколько минут.

Ресурсы этого задания и задания «Облачный сервер (terraform)» имеют одинаковые имена: перед переключением удаляйте ресурсы другого.

## Видео

- Демонстрация: _ссылка_
- Разбор кода: _ссылка_

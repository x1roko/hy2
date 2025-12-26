#!/bin/bash

# 1. Загружаем переменные из .env
if [ -f .env ]; then
    set -a
    source .env
    set +a
else
    echo "❌ Ошибка: Файл .env не найден! Создайте его из .env.example"
    exit 1
fi

# Проверка обязательных переменных
if [ -z "$DOMAIN" ] || [ -z "$AUTH_PASSWORD" ]; then
    echo "❌ Ошибка: DOMAIN или AUTH_PASSWORD не установлены в .env"
    exit 1
fi

echo "--- 🚀 Настройка Hysteria для $DOMAIN ---"

# 2. Создаем структуру папок
mkdir -p config/certs
mkdir -p caddy_data
mkdir -p caddy_config

# 3. Генерируем конфиги из шаблонов
# Явно указываем переменные для подстановки, чтобы не повредить другие строки
if command -v envsubst >/dev/null 2>&1; then
    envsubst '$DOMAIN $AUTH_PASSWORD' < templates/server.yaml.tmpl > config/server.yaml
    envsubst '$DOMAIN $AUTH_PASSWORD' < templates/client.yaml.tmpl > config/client.yaml
    echo "✅ Конфигурации server.yaml и client.yaml созданы."
else
    echo "❌ Ошибка: envsubst не установлен. Установите пакет gettext-base (sudo apt install gettext-base)"
    exit 1
fi

# 4. Запускаем Caddy
echo "📡 Запуск Caddy для выпуска сертификатов..."
docker compose up -d caddy

# 5. Ожидание сертификата
echo "⏳ Ожидание SSL сертификатов (это может занять до 1-2 минут)..."
MAX_RETRIES=20
for ((i=1; i<=MAX_RETRIES; i++)); do
    # Ищем основной файл сертификата в глубине структуры Caddy
    CERT_SOURCE=$(find ./caddy_data -name "$DOMAIN.crt" -path "*certificates*" | head -n 1)
    
    if [ -f "$CERT_SOURCE" ]; then
        KEY_SOURCE="${CERT_SOURCE%.crt}.key"
        cp "$CERT_SOURCE" config/certs/fullchain.pem
        cp "$KEY_SOURCE" config/certs/privkey.pem
        echo "✅ Сертификаты успешно скопированы в config/certs/"
        break
    fi
    
    if [ $i -eq $MAX_RETRIES ]; then
        echo "❌ Ошибка: Сертификаты не найдены. Проверьте: docker compose logs caddy"
        exit 1
    fi
    
    echo "  ($i/$MAX_RETRIES) Ждем Caddy..."
    sleep 10
done

# 6. Запуск Hysteria
echo "🔥 Запуск контейнера Hysteria..."
docker compose up -d hysteria

echo "--- ✨ Настройка завершена! ---"
echo "Конфиг для клиента: ./config/client.yaml"
echo "--- Ссылка для подключения (Share URL) ---"
sleep 2
docker exec hysteria hysteria share -c /etc/hysteria/client.yaml

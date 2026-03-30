#!/bin/bash
set -e

# Git-информация
BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
TAG=$(git describe --tags --exact-match 2>/dev/null || git describe --tags --always 2>/dev/null || echo "dev")
COMMIT=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
DIRTY=$(git diff --quiet 2>/dev/null || echo "-dirty")

# Утилиты для сборки
UTILS=(yggdrasil yggdrasilctl genkeys)

# Расширения для ОС
declare -A EXT=(
    [linux]=""
    [windows]=".exe"
)

# Конфигурация целей
TARGETS=(
    "linux:386"
    "linux:amd64"
    "linux:loong64"
    "windows:386"
    "windows:amd64"
    "linux:arm64"
    "windows:arm64"
    "linux:arm:5"
    "linux:arm:6"
    "linux:arm:7"
    "linux:mips64"
    "linux:mips64le"
    "linux:riscv64"
    "linux:ppc64"
    "linux:ppc64le"
    "linux:s390x"
    "linux:mips"
    "linux:mipsle"
)

# Формируем имя архива
ARCHIVE_BASE="yggdrasil_go_${BRANCH}-${TAG}-${COMMIT}${DIRTY}"
ARCHIVE_NAME="${ARCHIVE_BASE}.zip"
BUILD_DIR="${ARCHIVE_BASE}"

echo "=== Начинаем сборку ==="
echo "Версия: ${TAG} (${COMMIT})"
echo "Ветка: ${BRANCH}"
echo "Архив: ${ARCHIVE_NAME}"
echo ""

# Создаём директорию для сборки
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

# Проверяем наличие GPG
GPG_AVAILABLE=false
if gpg -K &>/dev/null; then
    GPG_AVAILABLE=true
    echo "[OK] GPG ключи найдены, подписи будут созданы"
else
    echo "[ПРЕДУПРЕЖДЕНИЕ] GPG ключи не найдены, подписи пропущены"
fi
echo ""

# Сборка и подпись каждого файла
for UTIL in "${UTILS[@]}"; do
    for TARGET in "${TARGETS[@]}"; do
        
        IFS=':' read -r OS ARCH ARMVER <<< "$TARGET"
        
        if [[ "$ARCH" == "arm" && -n "$ARMVER" ]]; then
            ARCH_SUFFIX="armv${ARMVER}"
            export GOARM="$ARMVER"
        else
            ARCH_SUFFIX="$ARCH"
            unset GOARM
        fi
        
        FILENAME="${UTIL}-${BRANCH}-${TAG}-${COMMIT}-${OS}-${ARCH_SUFFIX}${DIRTY}${EXT[$OS]}"
        FILEPATH="$BUILD_DIR/$FILENAME"
        
        echo ">>> Собираем: $FILENAME"
        echo "    GOOS=$OS GOARCH=$ARCH ${GOARM:+GOARM=$GOARM }CGO_ENABLED=0"
        
        if ! GOOS="$OS" GOARCH="$ARCH" CGO_ENABLED=0 go build \
            -trimpath \
            -ldflags "-s -w -buildid= -X github.com/yggdrasil-network/yggdrasil-go/src/version.buildVersion=${TAG}" \
            -o "$FILEPATH" \
            "./cmd/$UTIL" 2>&1; then
            
            echo "    [ОШИБКА] Сборка провалена для $TARGET"
            continue
        fi
        
        if command -v file &>/dev/null; then
            file "$FILEPATH" | sed 's/^/    /'
        fi
        
        if [[ "$OS" == "linux" && ! -x "$FILEPATH" ]]; then
            chmod +x "$FILEPATH"
        fi
        
        # === ПОДПИСЬ КАЖДОГО ФАЙЛА ===
        if [[ "$GPG_AVAILABLE" == true ]]; then
            echo "    Подпись: ${FILENAME}.asc"
            gpg --detach-sign --armor --output "${FILEPATH}.asc" "$FILEPATH"
        fi
        
        echo ""
    done
done

# === СЖАТИЕ В ZIP ===
echo "=== Создание архива ==="
echo "Метод: Deflate, уровень 9 (максимальный)"

rm -f "$ARCHIVE_NAME"
zip -r -9 -v "$ARCHIVE_NAME" "$BUILD_DIR/"

ARCHIVE_SIZE=$(stat -c%s "$ARCHIVE_NAME" 2>/dev/null || stat -f%z "$ARCHIVE_NAME")
echo ""
echo "Архив создан: $ARCHIVE_NAME ($(numfmt --to=iec-i --suffix=B $ARCHIVE_SIZE 2>/dev/null || echo "${ARCHIVE_SIZE} bytes"))"

# === ПОДПИСЬ АРХИВА ===
if [[ "$GPG_AVAILABLE" == true ]]; then
    echo ""
    echo "=== Подпись архива ==="
    rm -f "${ARCHIVE_NAME}.asc"
    gpg --detach-sign --armor "$ARCHIVE_NAME"
    
    if [[ -f "${ARCHIVE_NAME}.asc" ]]; then
        echo "Подпись создана: ${ARCHIVE_NAME}.asc"
        
        echo ""
        echo "=== Проверка подписи архива ==="
        gpg --verify "${ARCHIVE_NAME}.asc" "$ARCHIVE_NAME" && echo "[OK] Подпись архива верна"
    fi
fi

# === ИТОГИ ===
echo ""
echo "=== Итоги ==="
echo ""

echo "--- Файлы ---"
ls -lh "$ARCHIVE_BASE"* 2>/dev/null | awk '{print "  " $0}'

echo ""
echo "--- Подписи внутри архива ---"
find "$BUILD_DIR" -name "*.asc" | wc -l | xargs echo "Всего подписей:"

echo ""
echo "--- Содержимое архива ---"
unzip -l "$ARCHIVE_NAME" | tail -4

echo ""
echo "Директория: $(pwd)"
echo "Готово!"

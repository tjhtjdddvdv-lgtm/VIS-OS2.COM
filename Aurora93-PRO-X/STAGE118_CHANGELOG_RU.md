# Stage 118 — проверка отдельных El Torito boot images

Дата: 2026-12-01

## Изменения

- `check_iso.sh` требует одну bootable BIOS- и одну bootable UEFI-запись.
- Boot images извлекаются по каталогу через `xorriso -extract_boot_images`, а не
  по обычным ISO-путям.
- Проверяется наличие и ненулевой размер отдельных BIOS и UEFI boot images,
  включая скрытые образы.
- Проверка настоящих IA32 и x86-64 EFI fallback-бинарников сохранена.
- Добавлены отрицательные тесты для отсутствующих/пустых boot images и
  неbootable-записей.

## Проверки

`tests/test_check_iso.sh` использует mock `xorriso`, `objdump` и `file`.
Он проверяет логику валидатора (10 сценариев), но не заменяет проверку настоящего ISO.

На этом этапе реальный ISO не собирался, `xorriso` в среде разработки отсутствует,
Legacy BIOS/UEFI загрузка и DIGMA Citi 1804 не тестировались.

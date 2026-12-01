# Матрица загрузки MULTI-UEFI

| Прошивка | Путь на ISO | Требование |
|---|---|---|
| UEFI IA32 | EFI/BOOT/BOOTIA32.EFI | Настоящий 32-битный EFI-бинарник |
| UEFI x86-64 | EFI/BOOT/BOOTX64.EFI | Настоящий 64-битный EFI-бинарник |
| Legacy BIOS | Отдельный El Torito BIOS image | GRUB i386-pc и BIOS boot image |

Один EFI-бинарник не может одновременно иметь обе архитектуры. На одном ISO
можно разместить оба fallback-файла; прошивка выбирает подходящий по формату.
Secure Boot пока не заявляется. Поддержка 64-битного ядра на IA32 UEFI требует
отдельной проверки mixed-mode EFI и совместимости ядра.

## Проверка готового ISO

`Aurora93-PRO-X/scripts/check_iso.sh IMAGE.iso` проверяет:

- ровно одну bootable BIOS-запись и ровно одну bootable UEFI-запись;
- извлекаемый и непустой BIOS El Torito image для Legacy BIOS;
- извлекаемый и непустой UEFI El Torito image;
- `/EFI/BOOT/BOOTIA32.EFI` и `/EFI/BOOT/BOOTX64.EFI` существуют и имеют
  соответственно `pei-i386` и `pei-x86-64` формат.

Для извлечения используется `xorriso -extract_boot_images`. Это важно, потому
что El Torito boot images могут быть скрытыми и не иметь обычного пути в дереве
ISO. Нельзя считать отсутствие строки `El Torito img path` доказательством
отсутствия boot image; каталог и сами образы проверяются отдельно.

Регрессионные проверки используют mock `xorriso` и не доказывают, что реальный
ISO загружается на физическом устройстве. После сборки всё равно необходимы
проверка настоящего образа, тест Legacy BIOS и отдельные тесты IA32/x86-64 UEFI.

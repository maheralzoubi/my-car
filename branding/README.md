# Miqdam Car — هوية مقدام كار

**الاسم:** Miqdam Car · مقدام كار. «مقدام» تعني الجريء الذي يتقدّم.

**الشعار:** عدّاد فحص مؤشّره علامة صح، أي «سيارتك سليمة». القوس والعلامات أبيض، وعلامة الصح رملية، على بلاطة بتدرّج بنفسجي.
- `miqdam_mark.svg`: الشعار وحده على خلفية شفافة.
- `miqdam_icon.svg`: أيقونة التطبيق، أي البلاطة البنفسجية والشعار.
- `preview.png`: لوحة معاينة، وهي غير مضمّنة في التطبيق.

## الألوان (`lib/core/constants/app_colors.dart`)

| الرمز | اللون | الاستخدام |
|---|---|---|
| `brandPrimary` | `#9B8CFF` | الأزرار، الروابط، الحالات النشطة |
| `brandPrimaryDeep` | `#4A35D1` | أسفل تدرّج البلاطة |
| `Brand.tileTop` | `#8E7CFF` | أعلى تدرّج البلاطة |
| `brandSecondary` | `#F4C58A` | لون رملي للتمييز والشارات |
| `backgroundDark` | `#0C0B12` | الخلفية، حبر بلمسة بنفسجية |
| `backgroundDeep` | `#1B1640` | أعلى تدرّج الشاشات الانسيابية |

`accentCyan` و`accentOrange` اسمان قديمان، وهما الآن مرادفان لـ`brandPrimary` و`brandSecondary`.

## الخطوط
- **Reem Kufi** (`assets/fonts/ReemKufi-Variable.ttf`، رخصة OFL): لشعار الكلمة «مقدام / MIQDAM CAR» فقط. هذا خط متغيّر، فحدّد الوزن عبر `FontVariation.weight` كما في `MiqdamWordmark.style`.
- **IBM Plex Sans Arabic**: لبقية نصوص الواجهة.

## في الكود
`lib/core/ui_kit/kit_brand.dart`: الودجات `MiqdamMark` و`MiqdamLogoTile` و`MiqdamWordmark` و`MiqdamInlineLogo`.

## توليد الأيقونات
```sh
python3 branding/generate_icons.py   # يحتاج Pillow فقط
```
يكتب السكربت أيقونات iOS وشاشة الإطلاق، وأيقونات Android (العادية والمتكيّفة والأحادية اللون) وشعار الإطلاق، وأيقونات الويب. هندسة الشعار مكرّرة في `_GaugePainter` داخل `kit_brand.dart`، فعدّل الملفين معاً.

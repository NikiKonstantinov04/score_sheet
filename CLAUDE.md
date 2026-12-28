# Bridge Scorer (score_sheet)

Flutter приложение за записване на резултати от спортен бридж: режим „Каре“ (една маса с HCP задължения) и „Отборно“ (две маси, IMP). Работи на Android и Windows. За iOS има папка, но не е проверявано. Web не се компилира, защото DDS ползва `dart:ffi`.

## Език
- Комуникацията с потребителя е **само на български**.
- Коментарите в кода, текстовете в UI и commit съобщенията са на български (напр. „Fix в режим каре и qr-код“).

## Команди
- `flutter pub get` – зависимости
- `flutter analyze` – lint (`flutter_lints`, виж `analysis_options.yaml`)
- `flutter test test/scoring_test.dart` – тестовете за точкуването (основните)
- `flutter test` – всички тестове
- `flutter run -d windows` – стартиране

`flutter test` стартира бавно на тази машина (~1.5 мин), самите тестове отнемат под секунда. Пускай конкретен файл, а не целия набор, когато е възможно.

## Структура
- `lib/models/` – `Board` (зона и дилър от номера, цикъл от 16), `Contract`, `Game` (точкуване на раздаване в `_calculateScore`), `Match`, `Bid` (анонси).
- `packages/dds/` – double dummy solver DDS 2.9.0 (C++, `dart:ffi`), компилира се от `hook/build.dart`. Кодът в `third_party/` не се форматира и не се променя без нужда.
- `lib/scoring/scoring.dart` – `scoreToImps`, `TeamMatch` (отборно), `MatchScoring` (обвивка за двата режима).
- `lib/scoring/kare.dart` – таблиците със задължения по HCP и уязвимост, `calculateKare`.
- `lib/screens/` – екрани; `lib/services/` – `StorageService` (shared_preferences), `QrService`, `ThemeService`.
- `test/scoring_test.dart` – тестове за модели и точкуване.

## Правила
- Логиката за точкуване е ядрото на приложението. Всяка промяна в `lib/scoring/` или `lib/models/game.dart` идва с тест в `test/scoring_test.dart`, включително граничните стойности на таблиците.
- Резултатите се пазят като JSON в shared_preferences (`toJson`/`fromJson`). Промените в моделите трябва да четат и старите записи (нови полета с `??` по подразбиране).
- Правилата на бриджа и таблиците са описани в skill-а `bridge-scoring`.

## Автоматизации (.claude/)
- След всяка редакция на `.dart` файл hook пуска `dart format`.
- Ако в хода са пипани `lib/scoring/`, `lib/models/` или `test/scoring_test.dart`, в края му се пуска `flutter test test/scoring_test.dart`. Ако тестовете паднат, Claude получава грешката и трябва да я поправи.
- `/release <версия>` – вдигане на версията, тестове, build и commit.
- Subagent `scoring-verifier` – проверява промени в точкуването спрямо правилата.

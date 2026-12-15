---
name: release
description: Подготвя нова версия на Bridge Scorer – вдига версията в pubspec.yaml, пуска analyze и тестове, прави build и commit „Версия X.Y“.
argument-hint: "<версия, напр. 2.4> [apk|web|windows|all]"
disable-model-invocation: true
---

# Нова версия: $ARGUMENTS

Говори с потребителя на български.

1. **Проверка на състоянието.** `git status --short`. Ако има некомитнати промени, които не са част от версията, спри и попитай какво да правиш с тях.
2. **Версия.** Първият аргумент е версията (напр. `2.4` → `2.4.0`). В `pubspec.yaml` смени `version: A.B.C+N` на новата версия и вдигни build номера `N` с 1. Ако версия не е подадена, предложи следващата спрямо последния commit „Версия …“ (`git log --oneline --grep="Версия" -1`) и попитай.
3. **Проверки.** Пусни `flutter analyze` и `flutter test`. При грешки спри и ги покажи. Не прави release с падащи тестове.
4. **Build.** Според втория аргумент (по подразбиране `apk`):
   - `apk` → `flutter build apk --release`
   - `web` → `flutter build web --release`
   - `windows` → `flutter build windows --release`
   - `all` → всичките три
   Командите са дълги, пускай ги във фонов режим. Накрая покажи пътищата до готовите файлове.
5. **Commit.** Покажи diff-а на `pubspec.yaml` и предложения commit „Версия X.Y“ (в стила на историята). Направи commit само след потвърждение. Не правиш push или tag, освен ако потребителят изрично не поиска.

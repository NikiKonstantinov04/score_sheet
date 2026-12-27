# dds

Double dummy solver за Bridge Scorer. Компилира се автоматично от `hook/build.dart` при `flutter run`, `build` и `test`.

- `third_party/dds/` – [DDS 2.9.0](https://github.com/dds-bridge/dds/tree/v2.9.0) от Bo Haglund и Søren Hein, лиценз Apache 2.0.
- `src/bridge_dds.cpp` – тънка C обвивка с две функции: таблица с par и оценка на всяка карта в момент от играта.
- `lib/dds.dart` – функциите за Dart.

## Разлики спрямо оригиналния DDS 2.9.0

- `src/dds.cpp` липсва: инициализацията при зареждане се прави от обвивката при първото извикване.
- `src/System.cpp`: под Linux/Android паметта се чете със `sysconf`, а не през външните команди `free` и `awk`.
- Папките `Makefiles`, `doc`, `examples`, `hands` и `test`, както и `Exports.def` и `dds.rc`, не са копирани.

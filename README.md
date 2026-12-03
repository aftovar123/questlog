# Questlog

[![CI](https://github.com/aftovar123/questlog/actions/workflows/ci.yml/badge.svg)](https://github.com/aftovar123/questlog/actions/workflows/ci.yml)

Catálogo de videojuegos hecho en Flutter, la idea de fondo 
("Letterboxd para videojuegos") es más grande; esta v1 se
recorta a demostrar Clean Architecture, manejo de estado con Bloc y Cubit, consumo
real de API con Dio, persistencia local con Hive, y testing en varias capas.

**Catálogo**
![Lista de juegos con búsqueda y filtro por género](docs/screenshots/games-list.png)

**Detalle + diario**
![Detalle de un juego con el diario personal: estado, calificación y nota](docs/screenshots/game-detail-diary.png)

**Mi diario (6 juegos reales)**
![Diario con 6 juegos marcados: distintos estados, calificaciones y géneros](docs/screenshots/diary-6games.png)

**Estadísticas**
![Estadísticas calculadas en vivo sobre esos mismos 6 juegos: 6 en el diario, 4 completados, 4.8/5 de promedio, Action como género favorito](docs/screenshots/stats.png)

## Arquitectura

```
lib/
  app/            # composición: router, inyección de dependencias, widget raíz
  core/           # Result/Failure, cliente Dio, interceptor de sesión expirada,
                  # y widgets compartidos entre features
  features/
    games/
      domain/       # Game/Genre (entidades), GamesRepository (contrato),
                    # GetGames/GetGameDetail/GetGenres (casos de uso)
      data/         # GameModel/GenreModel, GamesRemoteDataSource (RAWG),
                    # GamesRepositoryImpl
      presentation/ # GamesBloc / GameDetailCubit + estados, páginas y
                    # widgets
    diary/
      domain/       # PlayStatus, DiaryEntry (entidad), DiaryRepository
                    # (contrato), casos de uso
      data/         # DiaryEntryModel, DiaryLocalDataSource (Hive),
                    # DiaryRepositoryImpl
      presentation/ # DiaryCubit/DiaryListCubit + estados, DiarySection,
                    # la pantalla "Mi diario"
  l10n/           # app_en.arb / app_es.arb + código generado (gen-l10n)
```

Regla de dependencia: `domain` no importa Flutter ni Dio. `data` implementa
las interfaces que `domain` define. `presentation` solo conoce `domain`
(a través de los casos de uso) y a Flutter.

Los errores se modelan como valores: `Result<T>` sellado (`Ok` / `Err`), nunca
excepciones subiendo hasta la UI. El repositorio traduce `DioException` a un
`Failure` de dominio; `GamesBloc` expone estados `Initial/Loading/Empty/Loaded/Failed`.

### Cubit o Bloc

Por defecto, Cubit: métodos que emiten estados, sin ceremonia de eventos. Es lo
que usan el detalle, los géneros, el diario y las estadísticas, donde cada
acción llega sola y no compite con otra.

El catálogo es un `GamesBloc` porque ahí el problema es cómo se cruzan los
eventos: las teclas llegan más rápido que las respuestas, una búsqueda nueva
debe ganarle a una vieja y el scroll puede pedir la misma página dos veces.
Con Bloc, cada regla es un transformer en el evento:

| Evento | Transformer | Qué resuelve |
| --- | --- | --- |
| `GamesSearchChanged` | debounce de 400ms + `restartable()` | no busca letra por letra |
| `GamesRequested` (enter, chip, reintentar) | `restartable()`, sin debounce | busca ya y descarta la tecla pendiente |
| `GamesNextPageRequested` | `droppable()` | ignora el scroll mientras carga una página |

Las dos primeras comparten un solo handler (`GamesQueryEvent`), así una
búsqueda nueva cancela la anterior sin importar cuál de las dos la empezó. El
transformer combinado vive en `core/bloc/event_transformers.dart`.

Antes, `GamesCubit` resolvía lo mismo a mano con un `Timer` y un contador de
peticiones. Los Cubits que siguen usando ese contador (`DiaryListCubit`,
`StatsCubit`) lo necesitan solo para el botón de reintentar, y no justifican
pasar a eventos.

## Requisitos

- Flutter 3.47.2 (la misma versión fijada en el proyecto real que motivó esto)
- Una API key gratuita de [RAWG](https://rawg.io/apidocs) (20k requests/mes)

## Cómo correrlo

```bash
flutter pub get
flutter run -d chrome --dart-define=RAWG_API_KEY=tu_api_key
```

Sin la key, la app corre igual mostrando el estado de error con botón de
reintentar — es intencional, demuestra el manejo de errores de red.

## Funcionalidad

- **Catálogo**: grid de juegos con búsqueda y filtro por género, consumiendo
  `/games` y `/genres` de RAWG en tiempo real — los chips reflejan la
  taxonomía real de la API, no una lista fija a mano.
- **Búsqueda con debounce**: `GamesSearchChanged` espera 400ms sin teclear
  antes de buscar, en vez de pedir en cada tecla.
- **Detalle enriquecido**: la tarjeta transiciona al instante (`Hero`) con los
  datos que ya trajo la navegación; una segunda llamada a `/games/{id}` la
  completa con géneros, plataformas y descripción, degradándose con gracia si
  esa llamada falla.
- **Scroll infinito**: pagina con el campo `next` real que devuelve RAWG, no
  adivinando si una página llegó llena.
- **Reentrada protegida**: en el catálogo, `restartable()` cancela la
  búsqueda en curso cuando llega una nueva; en los Cubits del diario, un
  número de secuencia interno descarta respuestas viejas que llegan tarde.
- **Diario personal**: estado (Backlog/Jugando/Completado), calificación de 1
  a 5 y nota, persistidos con Hive (no `sqflite`, para que también funcione en
  Flutter Web vía IndexedDB). Calificación y nota se guardan juntas con una
  sola acción explícita ("Guardar reseña").
- **Mi diario**: lista todo lo marcado, más reciente primero, componiendo
  `diary` y `games` sin acoplar sus dominios. CRUD completo — deslizar para
  eliminar una entrada, con confirmación.
- **Estadísticas**: 4 métricas calculadas en vivo desde lo que hay guardado en
  Hive — juegos en el diario, completados, calificación promedio y género
  favorito — vía `computeDiaryStats`, una función pura sin repositorio ni
  async.
- **Sesión expirada**: `SessionAwareErrorInterceptor` detecta un 401 y solo
  notifica; la capa de presentación decide qué hacer — separa "detectar" de
  "decidir".

## Tests

```bash
flutter test
flutter analyze
```

Corren solos en CI ([GitHub Actions](.github/workflows/ci.yml)) en cada push
y pull request a `main` — sin secretos ni API key: ningún test llama a RAWG
de verdad, todos mockean la capa de repositorio.

```mermaid
pie showData
    title 97 tests, por capa
    "diary" : 29
    "Bloc y Cubits de games" : 20
    "widgets" : 15
    "estadísticas" : 11
    "parseo de RAWG" : 9
    "casos de uso de games" : 8
    "core/network" : 5
```

Lo que vale la pena señalar:

- El repositorio del diario se prueba contra una instancia real de Hive
  (`hive_test`), no un mock — ahí sí importa probar la persistencia en sí.
- Reentrada protegida en `GamesBloc`/`DiaryListCubit`: una respuesta vieja
  que llega tarde no puede pisar el estado de una más reciente.
- Carrera entre scroll y búsqueda: una página que llega después de que empezó
  una búsqueda nueva no se agrega a los resultados nuevos.
- Debounce de búsqueda: varias teclas rápidas seguidas colapsan en una sola
  petición real, con el último valor.
- `updatedAt` se sella con lo que lee un `Clock` inyectado, no con
  `DateTime.now()` directo — así un test lo fija a un instante exacto en vez
  de asumir el momento justo en que corrió.


## Licencia

© 2026 Andrés Tovar Sandoval. Todos los derechos reservados. El código se publica solo como portafolio, para consulta y evaluación; no se permite copiarlo, modificarlo, redistribuirlo ni usarlo sin autorización escrita del autor. Ver [LICENSE](LICENSE).

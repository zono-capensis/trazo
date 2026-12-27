# Trazo

**Trazo** (`v1.0.0+1`) es una aplicación Flutter de dibujo colaborativo en tiempo real diseñada específicamente para tablets Android con lápiz óptico (**Samsung S Pen** y **Lenovo Pen**).

---

## Características principales

- **Entrada de lápiz y rechazo de palma:**
  - Captura nativa de `PointerDeviceKind.stylus` (tinta) e `invertedStylus` (borrador automático cuando el lápiz lo soporta).
  - Normalización de presión con curva gamma y suavizado exponencial para una respuesta consistente entre Samsung S Pen (EMR) y Lenovo Pen (AES/WGP/USI).
  - Modo **Solo lápiz** con rechazo estricto de palma/dedos para dibujar sin manchas accidentales.
  - Navegación fluida con **zoom/pan de dos dedos**, además de gestos rápidos: **toque de 2 dedos** para deshacer y **toque de 3 dedos** para rehacer.
- **Motor de renderizado fluido (alta tasa de refresco):**
  - Curvas **Bézier cuadráticas** continuas $C^1$ con subdivisión de De Casteljau para transiciones suaves de grosor por presión.
  - Aislamiento de trazos confirmados vs. trazo activo con doble `RepaintBoundary` y cacheo vectorial por capa en `ui.Picture` para mantener fluidez en pantallas de 120 Hz.
- **Pinceles y color:**
  - 4 herramientas diferenciadas: **Pluma** (`pen`), **Lápiz de grafito** (`pencil` con opacidad y grano ligados a presión), **Marcador/Resaltador** (`marker` semitransparente sin marcas en uniones) y **Borrador** (`eraser` aislado por capa).
  - Control dinámico de **grosor base** y **opacidad** con vista previa en vivo.
  - Selector de color con **paleta rápida**, **colores recientes**, selector libre **HSV** (cuadro 2D + sliders) y entrada **HEX**.
- **Capas y plantillas:**
  - Sistema completo de capas con visibilidad, bloqueo, opacidad independiente, creación/eliminación y reordenamiento (drag & drop o subir/bajar).
  - 6 plantillas vectoriales generadas por código (sin assets pesados): **Hoja blanca**, **Cuadrícula**, **Puntos (dot grid)**, **Caligrafía**, **Isométrica** y **Perspectiva a 1 punto de fuga**.
  - Importación de **imagen local desde la galería** como capa de referencia bloqueada por defecto con opacidad ajustable.
- **Sincronización en tiempo real y modo Offline:**
  - Protocolo JSON (`SyncMessage`) desacoplado mediante la abstracción `SyncService` y transporte **WebSocket** con reconexión automática por backoff exponencial.
  - Servidor WebSocket embebido en red local (Wi-Fi) para emparejar dos tablets con código corto de **6 caracteres** sin necesidad de backend en la nube (y compatible con servidores WebSocket externos).
  - Envío incremental de puntos agrupados (`stroke_points_delta` cada ~24 ms), **cursores en vivo** con nombre y color, resolución determinista de conflictos (`timestamp` → `authorId` → `id`), historial **undo/redo aislado por `authorId`** y **cola persistente offline** con despacho idempotente al reconectar.
- **Persistencia local, UX de tablet y exportación:**
  - Guardado local en JSON con índice ligero (`index.json`), **autoguardado con debounce** (2 s) y galería **"Mis lienzos"** (crear, abrir, renombrar y eliminar).
  - Barra flotante en **modo oscuro**, arrastrable y acoplable a cualquier borde (arriba, abajo, izquierda, derecha o flotante) y modo **Pantalla limpia / Zen**.
  - Exportación fuera de pantalla a **PNG** (con transparencia opcional) y **JPG** en resolución `1x` o `2x`, con guardado en dispositivo y menú nativo para compartir.

---

## Arquitectura del proyecto (`lib/`)

```text
lib/
├── main.dart               # Punto de entrada, tema oscuro y pantalla principal CanvasScreen
├── models/                 # Modelos inmutables serializables a JSON (Stroke, StrokePoint, BrushType,
│                           # DrawingLayer, CanvasTemplate, CanvasDocument)
├── canvas/                 # DrawingCanvas, DrawingController, StrokeRenderer, TemplateRenderer,
│                           # PressureNormalizer, CommittedPictureCache, RemoteCursorsOverlay
├── state/                  # DrawingHistory (undo/redo por authorId), LayerManager,
│                           # ToolController y ToolbarLayoutController (docking/Zen)
├── sync/                   # Abstracción SyncService, protocolo SyncMessage, WebSocketSyncService,
│                           # LocalRoomServer, StrokeDeltaBatcher, OfflineSyncQueue, CanvasSyncCoordinator
├── storage/                # Abstracción CanvasRepository, FileCanvasRepository (índice ligero)
│                           # y AutoSaveController con debounce
├── export/                 # ExportOptions y CanvasExporter (renderizado offscreen PNG/JPG + share)
└── widgets/                # FloatingToolbar, ColorPickerPanel, StrokeSettingsPanel, LayersPanel,
                            # TemplatesPanel, SyncSessionPanel, ProjectsGalleryDialog y ExportDialog
```

---

## Compilación, pruebas y generación de APK

### Requisitos
- Flutter SDK `>= 3.50` / Dart SDK `^3.14.3`
- Android SDK configurado (`ANDROID_HOME`) para compilar el APK

### Comandos principales

```bash
# 1. Instalar dependencias
flutter pub get

# 2. Análisis estático (debe pasar con 0 advertencias/errores)
flutter analyze

# 3. Ejecutar suite completa de pruebas unitarias y de widgets
flutter test --timeout 15s

# 4. Ejecutar en una tablet conectada por ADB
flutter run

# 5. Generar el APK de release para Android
flutter build apk --release
```

El APK final se genera en:

```text
build/app/outputs/flutter-apk/app-release.apk
```

---

## Guía rápida: conectar dos tablets en una misma sala

Asegúrate de que ambas tablets (por ejemplo, **Samsung Galaxy Tab** y **Lenovo Tab**) estén conectadas a la **misma red Wi-Fi** (o apuntando al mismo servidor WebSocket):

1. **En la Tablet 1 (anfitriona):**
   - Toca el botón **Sesión** en la barra flotante.
   - Opcionalmente escribe tu nombre visible para el cursor (ej. `Galaxy Tab`).
   - Pulsa **Crear sala** (deja la URL vacía para iniciar el servidor local Wi-Fi integrado).
   - Verás en pantalla el **código de sala de 6 caracteres** (ej. `K7M9PQ`) y la **URL local** (ej. `ws://192.168.1.42:8765`).

2. **En la Tablet 2 (invitada):**
   - Toca el botón **Sesión** en la barra flotante y escribe tu nombre (ej. `Lenovo Tab`).
   - En **Unirse a una sala**, introduce el **código de 6 caracteres** y la **URL WebSocket** mostrados en la Tablet 1.
   - Pulsa **Unirse**.

3. **Dibujo colaborativo en vivo:**
   - El estado cambiará a **`Conectado (2/2)`** en ambas tablets y el lienzo existente se sincronizará automáticamente (`full_state_sync`).
   - Verás el cursor y los trazos de la otra persona en tiempo real; cada tablet conserva su propio historial de **Deshacer / Rehacer** sin borrar los trazos de la otra persona.
   - Si el Wi-Fi se corta brevemente, los cambios locales quedan en la cola persistente offline y se sincronizan automáticamente al reconectar.

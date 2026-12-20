<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../assets/lymma-logo-horizontal-dark.svg">
    <img src="../../assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center">
  <a href="../../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a> ·
  <strong>Español</strong>
</p>

<p align="center"><strong>Planifica tu entrenamiento con Mochi en el iPhone. Registra tus series y carreras con el Apple&nbsp;Watch.</strong></p>

<p align="center">
  <a href="../../packages/training-core/README.md"><img src="../../assets/badges/badge-swift.svg" alt="Swift 6"></a>
  <a href="../tech-stack.md"><img src="../../assets/badges/badge-swiftui.svg" alt="SwiftUI"></a>
  <a href="../../apps/README.md"><img src="../../assets/badges/badge-xcode.svg" alt="Xcode"></a>
  <a href="../verification.md"><img src="../../assets/badges/badge-xctest.svg" alt="XCTest"></a>
  <a href="../../apps/ios/README.md"><img src="../../assets/badges/badge-ios.svg" alt="iOS 18+"></a>
  <a href="../../apps/watchos/README.md"><img src="../../assets/badges/badge-watchos.svg" alt="watchOS 11+"></a>
  <a href="https://gitee.com/huangyaozeng5201/lymma/stargazers"><img src="../../assets/badges/badge-star.svg" alt="Ver quién ha dado una estrella a Lymma en Gitee"></a>
  <a href="https://gitee.com/huangyaozeng5201/lymma/members"><img src="../../assets/badges/badge-fork.svg" alt="Ver las bifurcaciones de Lymma en Gitee"></a>
</p>

<p align="center">
  <a href="#inicio-rápido">Inicio&nbsp;rápido</a> ·
  <a href="../../DESIGN.md">Diseño</a> ·
  <a href="../../CONTRIBUTING.md">Contribuir</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-hero-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-hero-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-hero-dark.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-hero-light.jpg" width="100%" alt="Mochi de Lymma en la pista, la pantalla de entrenamiento del iPhone y el Apple Watch con correa deportiva negra en la octava repetición de la tercera serie">
</picture>

<p align="center">
  <sub>Interfaz en chino simplificado · Capturas de pruebas del <a href="#iphone">iPhone</a> · Vistas estáticas del <a href="#apple-watch">Apple&nbsp;Watch</a> · Datos de ejemplo e imágenes generadas por IA</sub>
</p>

[Conectar el iPhone en modo Debug al Mac por la red local](../production/mac-lan.md)

## iPhone

«Hoy tengo 20 minutos. ¿Qué puedo hacer?» Escribe a Mochi o mantén pulsado el micrófono para hablar en chino. Empieza a entrenar desde ahí, consulta el calendario y las comidas en Salud o busca ideas para correr en la pestaña Social.

<picture>
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-tour-compact.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-tour.jpg" width="100%" alt="Mensaje de Mochi, calendario de entrenamiento, receta de salmón a la plancha y publicaciones recomendadas">
</picture>

<p align="center">
  <sub><a href="../../assets/previews/lymma-iphone/lymma-mochi-home.png">Entrenamiento</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-mochi-read.png">Mensaje</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-mochi-chat.png">Chat</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-mochi-schedule.png">Recordatorios</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-sport-calendar.png">Calendario</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-v3-health.jpg">Salud</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-food-recipe.png">Receta</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-v3-social.jpg">Social</a></sub>
</p>

**Registra tu primera serie.** Inicia sesión, abre Salud → Detalles del entrenamiento y anota las sentadillas sin peso. Revisa las repeticiones y guarda la serie. Podrás consultarla en Social → Perfil → Historial de entrenamiento. El recuento simulado de elevaciones de rodillas es solo una demostración.

## Apple Watch

Elige fuerza para ver la serie y las repeticiones. Al terminar la serie, un anillo en el borde de la pantalla indica cuánto descanso te queda. Al correr puedes consultar la distancia, el ritmo y el progreso hacia tu meta.

<picture>
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-watch/lymma-watch-tour-compact.jpg">
  <img src="../../assets/previews/lymma-watch/lymma-watch-tour.jpg" width="100%" alt="Selección de entrenamiento, preparación, descanso de 42 segundos y progreso de la carrera en el Apple Watch">
</picture>

<p align="center">
  <sub><a href="../../assets/previews/lymma-watch/lymma-watch-start.png">Inicio</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-ready.png">Preparación</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-lift.png">Repeticiones</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-rest.png">Descanso</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-run.png">Carrera</a></sub>
</p>

Las vistas del reloj se han creado con SwiftUI y datos de ejemplo. Puedes consultar el historial en el reloj. Guardar datos en Salud de Apple requiere permiso y la transferencia al iPhone puede quedar en cola.

<details>
<summary>Archivo · Interfaz anterior del iPhone con cinco pestañas y vídeo de uso</summary>

[▶ Demo de 29 segundos](../../assets/media/lymma-iphone-interactions.mp4) · [Modo claro](../../assets/previews/lymma-iphone/lymma-overview-light.jpg) · [Modo oscuro](../../assets/previews/lymma-iphone/lymma-overview-dark.jpg)

- **Pantallas principales**　[Inicio](../../assets/previews/lymma-iphone/lymma-home-light.png) · [Entrenamiento](../../assets/previews/lymma-iphone/lymma-library.png) · [Comidas](../../assets/previews/lymma-iphone/lymma-nutrition.png) · [Comunidad](../../assets/previews/lymma-iphone/lymma-community.png) · [Perfil](../../assets/previews/lymma-iphone/lymma-profile.png)
- **Entrenamiento**　[Cardio](../../assets/previews/lymma-iphone/lymma-cardio.png) · [Plan de entrenamiento](../../assets/previews/lymma-iphone/lymma-library-end.png) · [Contador simulado](../../assets/previews/lymma-iphone/lymma-camera.png) · [Revisión de repeticiones](../../assets/previews/lymma-iphone/lymma-review.png)
- **Comidas**　[Plan de hidratación](../../assets/previews/lymma-iphone/lymma-water-schedule.png) · [Registro de comidas](../../assets/previews/lymma-iphone/lymma-food-photo.png) · [Revisión de la comida](../../assets/previews/lymma-iphone/lymma-food-review.png) · [Recetas](../../assets/previews/lymma-iphone/lymma-food-library.png) · [Detalle de la receta](../../assets/previews/lymma-iphone/lymma-food-recipe.png) · [Menú semanal](../../assets/previews/lymma-iphone/lymma-food-plan.png) · [Lista de la compra](../../assets/previews/lymma-iphone/lymma-food-basket.png)
- **Comunidad**　[Historia de entrenamiento](../../assets/previews/lymma-iphone/lymma-post.png) · [Primeros 5 km](../../assets/previews/lymma-iphone/lymma-post-run.png) · [Siguiendo](../../assets/previews/lymma-iphone/lymma-friends.png) · [Salida en grupo](../../assets/previews/lymma-iphone/lymma-friends-story.png) · [Grupos](../../assets/previews/lymma-iphone/lymma-circles.png) · [Grupo de velocidad](../../assets/previews/lymma-iphone/lymma-circle-feed.png)
- **Perfil**　[Colección de insignias](../../assets/previews/lymma-iphone/lymma-badges.png) · [Detalle de la insignia](../../assets/previews/lymma-iphone/lymma-badge.png)
- **Ajustes**　[Vista general](../../assets/previews/lymma-iphone/lymma-settings.png) · [Apariencia](../../assets/previews/lymma-iphone/lymma-appearance.png) · [General](../../assets/previews/lymma-iphone/lymma-settings-general.png) · [Entrenamiento y repeticiones](../../assets/previews/lymma-iphone/lymma-settings-training.png) · [Comidas](../../assets/previews/lymma-iphone/lymma-settings-meals.png) · [Comunidad](../../assets/previews/lymma-iphone/lymma-settings-community.png) · [Datos y privacidad](../../assets/previews/lymma-iphone/lymma-settings-privacy.png) · [Acerca de Lymma](../../assets/previews/lymma-iphone/lymma-settings-about.png)

</details>

## Inicio rápido

En macOS, instala Xcode con Swift 6 y abre el proyecto desde la raíz del repositorio. Los paquetes de Swift están incluidos. Las funciones básicas no requieren Docker ni servidor de modelos.

```sh
open apps/lymma.xcodeproj
```

En la primera instalación, crea el archivo local `apps/Config/Local.xcconfig`, que Git ignora. Sustituye los valores de ejemplo por [tu equipo de firma y un identificador único](../../apps/README.md). Para actualizar la app, conserva los valores originales.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
LYMMA_BUNDLE_ID = org.example.lymma.demo
```

| Dispositivo | Esquema |
| --- | --- |
| [iPhone](../../apps/ios/README.md) · iOS 18+ | `lymma` |
| [Apple Watch](../../apps/watchos/README.md) · watchOS 11+ | `lymma-watch` |

Selecciona primero el iPhone conectado y después el esquema del Apple Watch enlazado. Pulsa <kbd>⌘R</kbd> para ejecutar o <kbd>⌘U</kbd> para probar.

Ejecuta `make check` con Git, Make y Python 3.9 o posterior. Los servicios opcionales solo permiten consultar su estado. Consulta los puertos en el [ejemplo de configuración](../../docker/.env.example).

## Estructura del repositorio

| Directorio | Contenido |
| --- | --- |
| [`apps/`](../../apps/README.md) | Apps para iPhone y Apple Watch, y MotionKit |
| [`packages/training-core/`](../../packages/training-core/README.md) | Reglas de entrenamiento y pruebas compartidas |
| `services/` · [`docker/`](../../docker/README.md) | Servicios opcionales en Python y entorno de Docker |
| [`docs/`](../../docs/README.md) · [`assets/`](../../assets/README.md) | Arquitectura, pruebas en dispositivos y recursos visuales |

El equipo creó Lymma desde cero durante BayHack. Tanto el [código](../../LICENSE) como los [recursos visuales](../../assets/LICENSE) originales del equipo se distribuyen bajo la licencia MIT.

[Historial de desarrollo](../../assets/media/README.md#开发记录) · [Datos, modelos, licencias y herramientas de IA](../../THIRD_PARTY_NOTICES.md) · [Portada](../../cover.jpg)

## Cómo contribuir

Ambas apps usan SwiftUI. El paquete local de Swift [TrainingCore](../../packages/training-core/README.md) reúne las reglas para agrupar series y gestionar las correcciones de los registros.

Al [informar de un problema](../../CONTRIBUTING.md), indica el dispositivo, los pasos para reproducirlo y el resultado esperado. Usa datos de ejemplo en las capturas.

<details>
<summary>Documentación técnica en chino simplificado</summary>

- [Configuración de Xcode](../../apps/README.md) · [Dispositivos y firma](../apple-platforms.md) · [Descripción del producto](../product.md) · [Hoja de ruta](../production/README.md)
- [Arquitectura](../architecture.md) · [Tecnologías](../tech-stack.md) · [Estructura del repositorio](../README.md)
- [CI/CD](../../ci/README.md) · [Pruebas en dispositivos](../verification.md)
- [Recursos](../../assets/README.md) · [Insignias](../../assets/badges/README.md) · [Guía de contribución](../../CONTRIBUTING.md)

</details>

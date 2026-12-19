<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../assets/lymma-logo-horizontal-dark.svg">
    <img src="../../assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center"><strong>Planifica el entrenamiento de hoy y lo que vas a comer después.</strong></p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a> ·
  <strong>Español</strong>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-overview-light.jpg" width="100%" alt="Lymma con espacio para el avatar, el resumen del día, los ejercicios, las comidas, la comunidad y las insignias">
</picture>

<p align="center">
  <a href="../../assets/previews/lymma-iphone/lymma-home-light.png">Inicio</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-library.png">Entrenamiento</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-nutrition.png">Comidas</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-community.png">Comunidad</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-profile.png">Perfil</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">Modo oscuro</a>
</p>

<p align="center"><sub>Capturas del simulador de iPhone con la interfaz en chino simplificado, datos de ejemplo y fotos generadas por IA. <a href="../../assets/media/lymma-iphone-interactions.mp4">Ver la demo de 29 segundos</a></sub></p>

## Pruébalo en el iPhone

**Organiza la semana**

Elige cuántos días quieres entrenar y añade saltos a la comba y flexiones de bíceps con mancuernas. El [contador de repeticiones](../../assets/previews/lymma-iphone/lymma-camera.png) es una simulación. Puedes corregir la cifra y guardar la serie en el dispositivo si el ejercicio admite el registro local.

**Prepara una cena para dos**

Elige el salmón a la plancha entre las 24 recetas y ajusta la cena a dos raciones. La [lista de la compra](../../assets/previews/lymma-iphone/lymma-food-basket.png) incluirá 300 g de salmón. La ingesta del día solo cambia cuando confirmas la comida.

**Lee historias de entrenamiento**

Descubre [cómo fue correr 5 km sin parar por primera vez](../../assets/previews/lymma-iphone/lymma-post-run.png), visita el grupo de escalada o abre la [colección de insignias](../../assets/previews/lymma-iphone/lymma-badges.png) en Perfil. Las comidas y la actividad en la comunidad solo se conservan durante la sesión. Las publicaciones no se envían a internet.

## Cronometra tu sesión con el Apple Watch

<img align="right" src="../../assets/previews/lymma-watch-timer.png" width="112" alt="Cronómetro en marcha con los botones de pausa y fin en el simulador de Apple Watch">

Inicia el cronómetro en la muñeca, páusalo durante los descansos y reanúdalo en la siguiente serie. Al confirmar el final, vuelve a cero.

El cronómetro funciona en primer plano. La medición de la frecuencia cardiaca, la conexión con Salud de Apple y la sincronización con el iPhone están pendientes.

<br clear="right">

## Ejecución local

Abre el proyecto en Xcode con Swift 6. Para usar el simulador no hace falta configurar la firma ni iniciar un servidor.

```sh
open apps/lymma.xcodeproj
```

Elige `lymma` con un simulador de iPhone (iOS 18 o posterior) o `lymma-watch` con uno de Apple Watch (watchOS 11 o posterior). Pulsa ⌘R para ejecutar la app y ⌘U para lanzar las pruebas. Usa `make check` en la raíz del repositorio para verificar el proyecto.

[Primeros pasos](../../apps/README.md) · [Guía del iPhone](../../apps/ios/README.md) · [Guía del Apple Watch](../../apps/watchos/README.md) · [Descripción del producto](../product.md)

<details>
<summary>Documentación técnica en chino simplificado</summary>

- [Guía de diseño](../../DESIGN.md) · [Arquitectura](../architecture.md) · [Elección de tecnologías](../tech-stack.md) · [Estructura del repositorio](../README.md)
- [Cuenta gratuita y SDK de Apple](../apple-platforms.md) · [Reglas de recuento y sincronización](../../packages/training-core/README.md)
- [CI/CD](../../ci/README.md) · [Pruebas en dispositivos](../verification.md) · [Recursos](../../assets/README.md) · [Insignias](../../assets/badges/README.md) · [Guía de contribución](../../CONTRIBUTING.md)

</details>

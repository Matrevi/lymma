<h1 align="center">Lymma</h1>

<p align="center"><strong>Cuenta las repeticiones con el iPhone y registra toda la sesión con el Apple Watch.</strong></p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a> ·
  <strong>Español</strong>
</p>

<p align="center">
  <a href="../product.md">Producto</a> ·
  <a href="../../apps/ios/README.md">iPhone</a> ·
  <a href="../../apps/watchos/README.md">Apple Watch</a> ·
  <a href="../architecture.md">Arquitectura</a> ·
  <a href="../../ci/README.md">CI/CD</a> ·
  <a href="../README.md">Documentación</a>
</p>

![El iPhone muestra elevaciones laterales y el resumen de tres ejercicios. El reloj muestra el tiempo y la frecuencia cardíaca.](../../assets/previews/training-preview.svg)

<p align="center"><sub>Diseño de interfaz en chino simplificado · Datos de ejemplo</sub></p>

## Combina varios ejercicios

**Prepara la sesión.** Añade press de banca y flexiones de bíceps con mancuernas o busca saltos de cuerda y saltos de tijera en la sección de cardio.

**Prueba el remo a una mano.** Si alguien cruza el encuadre tras la sexta repetición, el contador simulado se detiene. Reanuda el ejercicio para completar la séptima.

**Revisa el recuento.** Ajusta las repeticiones antes de terminar la vista previa. El historial no cambia.

## Funciones

| Durante el entrenamiento | Después del entrenamiento |
| --- | --- |
| **[Registro de actividad](../modules/recording.md)** · Consulta el tiempo y la frecuencia cardíaca en el reloj y la actividad diaria en el teléfono. | **[Historial](../modules/planning.md)** · Revisa las series semanales por grupo muscular y reutiliza un plan anterior. |
| **[Guía de movimientos](../modules/coach.md)** · Ajusta la cámara y sigue el recuento. Los grupos musculares se estiman según el ejercicio elegido. | **[Avatar y equipo](../modules/community.md)** · Personaliza tu avatar y elige qué compartir y con quién. |
| **[Registro manual](../../apps/ios/README.md)** · Guarda una serie sin reloj, sin acceso a la cámara o sin conexión a internet. | **[Menús y recetas](../modules/nutrition.md)** · Filtra recetas por ingredientes y restricciones alimentarias. Ajusta las raciones y reúne todo en una lista de compras. |
| **[Equipo y peso](../modules/equipment.md)** · Elige un ejercicio con mancuernas y confirma el peso y la unidad antes de registrar la serie. | **[Resumen diario](../modules/body-model.md)** · Revisa tus entrenamientos y comidas y elige una receta según la hora. |

## Dónde se guardan tus datos

El vídeo del entrenamiento y las repeticiones que confirmas se quedan en el iPhone. El [reconocimiento opcional](../../services/inference/README.md) solo envía la foto que eliges y autorizas en cada solicitud. El Apple Watch guarda la sesión en la app Salud de Apple. La [copia de seguridad privada](../../services/sync/README.md) está desactivada de forma predeterminada. La primera versión solo admite resúmenes de series confirmadas de los ejercicios admitidos. Compartir información con el equipo requiere una confirmación aparte.

## Guía de desarrollo

**Plataformas de destino** · iOS 18 o posterior y watchOS 11 o posterior<br>
**Herramientas** · Xcode, Swift y SwiftUI

Las guías detalladas están en chino simplificado.

- [Guía de diseño](../../DESIGN.md) · [Arquitectura](../architecture.md) · [Elección de tecnologías](../tech-stack.md) · [Estructura del repositorio](../README.md)
- [Cuenta gratuita y SDK de Apple](../apple-platforms.md) · [Reglas de recuento y sincronización](../../packages/training-core/README.md)
- [CI/CD](../../ci/README.md) · [Pruebas en dispositivos](../verification.md) · [Recursos](../../assets/README.md) · [Insignias](../../assets/badges/README.md) · [Guía de contribución](../../CONTRIBUTING.md)

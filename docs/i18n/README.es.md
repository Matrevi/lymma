<h1 align="center">luckystar</h1>

<p align="center"><strong>Cuenta las repeticiones con el iPhone y registra toda la sesión con el Apple Watch.</strong></p>

<p align="center">
  <a href="../apple-platforms.md"><img src="../../assets/badge-ios.svg" alt="iOS 17+" height="22"></a>
  <a href="../apple-platforms.md"><img src="../../assets/badge-watchos.svg" alt="watchOS 10+" height="22"></a>
  <a href="../tech-stack.md"><img src="../../assets/badge-swiftui.svg" alt="UI SwiftUI" height="22"></a>
  <a href="../tech-stack.md"><img src="../../assets/badge-xcode.svg" alt="IDE Xcode" height="22"></a>
</p>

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

![Ejemplo de una sesión de sentadillas. El iPhone marca la sexta repetición, el reloj muestra el tiempo y la frecuencia cardíaca y el resumen indica 24 repeticiones en tres series.](../../assets/training-preview.svg)

<p align="center"><sub>Diseño de interfaz en chino simplificado · Datos de ejemplo</sub></p>

## Desde la primera sentadilla hasta el resumen

**Coloca el iPhone a tu lado.** Elige la cámara frontal o trasera y coloca el teléfono en vertical. Ponte de perfil de modo que se vean las caderas, las rodillas y los tobillos. El reloj mide el tiempo de toda la sesión y el teléfono cuenta las repeticiones de cada serie.

**Alguien pasa después de la sexta repetición.** Cuando aparece otra persona en la imagen, el contador se detiene en seis. Vuelve a ponerte de pie para continuar. Así se evita contar como una sentadilla dos movimientos parciales separados por la interrupción.

**El contador marca siete, pero hiciste ocho.** Corrige la cifra antes de guardar la serie. El resumen de tres series de ocho mostrará 24 repeticiones. Selecciona un grupo muscular para ver qué ejercicios y series se le atribuyen.

## Funciones

| Durante el entrenamiento | Después del entrenamiento |
| --- | --- |
| **[Registro de actividad](../modules/recording.md)** · Consulta el tiempo y la frecuencia cardíaca en el reloj y la actividad diaria en el teléfono. | **[Historial](../modules/planning.md)** · Revisa las series semanales por grupo muscular y reutiliza un plan anterior. |
| **[Guía de movimientos](../modules/coach.md)** · Ajusta la cámara y sigue el recuento. Los grupos musculares se estiman según el ejercicio elegido. | **[Avatar y equipo](../modules/community.md)** · Personaliza tu avatar y elige qué compartir y con quién. |
| **[Registro manual](../../apps/ios/README.md)** · Guarda una serie sin reloj, sin acceso a la cámara o sin conexión a internet. | **[Menús y recetas](../modules/nutrition.md)** · Filtra recetas por ingredientes y restricciones alimentarias. Ajusta las raciones y reúne todo en una lista de compras. |
| **[Equipo y peso](../modules/equipment.md)** · Elige un ejercicio con mancuernas y confirma el peso y la unidad antes de registrar la serie. | **[Resumen diario](../modules/body-model.md)** · Revisa tus entrenamientos y comidas y elige una receta según la hora. |

## Dónde se guardan tus datos

El vídeo del entrenamiento y las repeticiones que confirmas se quedan en el iPhone. El [reconocimiento opcional](../../services/inference/README.md) solo envía la foto que eliges y autorizas en cada solicitud. El Apple Watch guarda la sesión en la app Salud de Apple. La [copia de seguridad privada](../../services/sync/README.md) está desactivada de forma predeterminada. La primera versión solo admite resúmenes de series confirmadas de sentadillas sin peso adicional. Compartir información con el equipo requiere una confirmación aparte.

## Guía de desarrollo

**Plataformas de destino** · iOS 17 o posterior y watchOS 10 o posterior<br>
**Herramientas** · Xcode, Swift y SwiftUI

Las guías detalladas están en chino simplificado.

- [Guía de diseño](../../DESIGN.md) · [Arquitectura](../architecture.md) · [Elección de tecnologías](../tech-stack.md) · [Estructura del repositorio](../README.md)
- [Cuenta gratuita y SDK de Apple](../apple-platforms.md) · [Reglas de recuento y sincronización](../../packages/training-core/README.md)
- [CI/CD](../../ci/README.md) · [Pruebas en dispositivos](../verification.md) · [Recursos](../../assets/README.md)

Los perfiles de aprovisionamiento de [Apple Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account) caducan a los siete días. Antes de una demostración, comprueba que la aplicación se abra en ambos dispositivos.

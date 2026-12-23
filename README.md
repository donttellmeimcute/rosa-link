# Rosa Link

Aplicación de código abierto para conectar un iPhone o un teléfono Android con una Radtel RT-950 Pro que use una versión compatible de Rosa.

**En desarrollo.** El primer banco de pruebas incluye el transporte Bluetooth LE, la estructura de ráfagas DMR y un servidor local de prueba. No instales esta compilación como sustituto del firmware de la radio. La aplicación y el firmware son proyectos separados.

## Desarrollo

Con Flutter 3.44.1 y los SDK de las plataformas que uses, ejecuta

```sh
flutter pub get
flutter test
flutter run
```

Las pruebas de red se ejecutan en la interfaz local con datos sintéticos. Evita publicar archivos de programación, credenciales de hotspot o imágenes personales en incidencias y solicitudes de cambios.

La compilación para iOS se realiza en el flujo manual de GitHub Actions con Xcode 26. La firma y la entrega a TestFlight se hacen por separado. El flujo no necesita claves de Apple.

## Licencia y créditos

Rosa Link se distribuye bajo GPLv3. La codificación de ráfagas DMR se adaptó a Dart a partir de Rosa, basada en el firmware de Hertzz58 para RT-950 Pro. Consulta [LICENSE](LICENSE).

# Rosa Link

Controla una Radtel RT-950 Pro por Bluetooth LE desde iPhone o Android. La app usa el protocolo de **Rosa Link** del firmware Rosa. Requiere una versión compatible de la radio, probada a partir de la 1.47r. La aplicación no contiene firmware, perfiles ni credenciales.

## Primer enlace

1. Enciende la radio y pulsa **\* → 0**. Espera a que aparezca «Buscando».
2. Concede acceso a Bluetooth en el teléfono, busca la radio en la app y selecciona el dispositivo cercano. Puede anunciarse como **walkie-talkie**.
3. Compara los seis dígitos en ambas pantallas. Pulsa **OK en la radio** solo si coinciden. El código sirve para esta sesión. No lo confundas con un PIN permanente.
4. Mantén la app abierta y la radio cerca. Al terminar, desconecta la app, suelta el PTT y pulsa **Back** en la radio antes de volver a operar por antena.

La app permite ver el estado de la radio, seleccionar una memoria y sintonizar los VFO A y B. Los límites de recepción y transmisión dependen del equipo, de la banda y del modo. Algunas frecuencias del VFO solo admiten recepción.

## Programar memorias

En **Canales** elige una memoria para editarla o una posición libre. El formulario se adapta al modo, incluido YOURCALL de ocho posiciones en D‑STAR. Comprueba los cambios y envíalos. La radio exige una pulsación física de **#** para guardar. **Back** cancela. Tras la confirmación, Rosa Link relee el registro de 128 bytes. Si se pierde la conexión durante el guardado, vuelve a leer la memoria antes de repetirlo. Conserva una copia de seguridad del perfil.

## Voz DMR por internet

En **Hotspot** elige BrandMeister o TGIF, comprueba el servidor, el ID DMR, el sufijo de sesión, la ranura y el destino privado o de grupo. Usa la **clave de hotspot** de tu red. La opción de guardarla utiliza el almacén seguro del teléfono. Puedes eliminarla desde el mismo formulario. Evita usar el mismo ID y sufijo en dos conexiones simultáneas.

Espera a que la radio indique **Internet · Sin RF**. El PTT y el micrófono internos envían voz DMR por Bluetooth y el teléfono la dirige al servidor. El audio de vuelta se reproduce en la radio. Este modo mantiene apagada la transmisión por antena y no requiere el micrófono del teléfono. El tráfico de voz Homebrew por UDP carece de cifrado extremo a extremo. El servidor recibe el identificador, los datos de conexión y la voz que envíes. Usa servidores de confianza. El cambio de aplicación o la pérdida de enlace pueden interrumpir la sesión.

### Si el servidor rechaza el registro

La compilación 4 anuncia un terminal simplex DMO. El registro Homebrew usa 438.800 MHz como referencia virtual de entrada y salida. Ese valor no modifica la sintonía ni la potencia de la Radtel. La ranura de voz TS1 o TS2 y el código de color se seleccionan por separado en **Servidor y ranura**.

Si el registro se detiene, comprueba el servidor y el sufijo. Elige un sufijo distinto del de cualquier otro hotspot conectado a la misma red con tu ID. La respuesta `MSTNAK` tras `RPTC` indica un rechazo al registrar el terminal una vez aceptada la autenticación. `MSTCL` indica que el servidor cerró la sesión. En ambos casos se puede reintentar sin volver a enlazar por Bluetooth. Si necesitas ayuda, incluye la versión, la red, la ranura y el código que ves. Conserva la clave en el teléfono.

## Fotos SSTV

Elige una foto y revisa el encuadre y la etiqueta antes de transferirla. Robot 36 usa **320 × 240** píxeles y PD120 **640 × 496**. El redimensionado y la compresión se hacen en el teléfono. La imagen preparada se transfiere a la RAM de la radio.

Para usar SSTV con esta versión, selecciona FM simplex de 144 a 148 MHz con transmisión habilitada y tiempo máximo suficiente. Antes de emitir, comprueba la frecuencia, tu autorización y que el canal esté libre. Debes confirmar con **#** en la radio y mantener pulsado el PTT físico. Al soltarlo se detiene la emisión. La app no activa el PTT por Bluetooth.

## Desarrollo y verificación

Usa Flutter 3.44.1 con los SDK de las plataformas que necesites. Desde la raíz del repositorio ejecuta

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test --no-pub
flutter run
```

Las pruebas incluyen la comparación de 128 ráfagas DMR con vectores de referencia, un servidor UDP local, sesiones de enlace simuladas, edición con confirmación, imágenes SSTV y tamaños de pantalla variados. Usan datos ficticios. Las pruebas de banco no garantizan acceso a una cuenta o un servidor en particular. No publiques perfiles, direcciones de dispositivos, credenciales ni fotos personales en incidencias.

Para iOS se compila en el flujo manual de GitHub Actions con Xcode 26. La firma y la entrega a TestFlight se hacen por separado. Para Android, una compilación de distribución puede usar un almacén local con alias `rosa-link` a través de las variables `ROSA_ANDROID_KEYSTORE` y `ROSA_ANDROID_PASSWORD`. Mantén todo el material de firma fuera del repositorio.

## Licencia y créditos

Rosa Link se distribuye bajo GPLv3 o posterior. La codificación de ráfagas DMR se adaptó a Dart a partir de Rosa, basada en el firmware de Hertzz58 para RT-950 Pro. Consulta [LICENSE](LICENSE). Este proyecto es independiente de Radtel, BrandMeister y TGIF.

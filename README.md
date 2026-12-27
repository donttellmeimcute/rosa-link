# Rosa Link

Controla una Radtel RT-950 Pro por Bluetooth LE desde iPhone o Android. La app usa el protocolo de **Rosa Link** del firmware Rosa. Requiere una versión compatible de la radio, probada a partir de la 1.47r. Para voz DMR en módulos Bluetooth de 9600 baudios usa Rosa 1.47s o posterior. Las versiones anteriores pueden perder bloques al mantener el PTT. La aplicación no contiene firmware, perfiles ni credenciales.

## Instalar en Android

Abre [GitHub Releases](https://github.com/donttellmeimcute/rosa-link/releases/latest) en el teléfono y descarga el **APK de Rosa Link** en la sección de archivos. El APK universal admite Android 7.0 o posterior con Bluetooth LE. Cada versión incluye un archivo `.sha256` para comprobar la descarga. La huella SHA-256 del certificado de firma está en [tool/android_cert.sha256](tool/android_cert.sha256).

## Primer enlace

1. Enciende la radio y pulsa **\* → 0**. Espera a que aparezca «Buscando».
2. Concede acceso a Bluetooth en el teléfono, busca la radio en la app y selecciona el dispositivo cercano. Puede anunciarse como **walkie-talkie**.
3. Compara los seis dígitos en ambas pantallas. Pulsa **OK en la radio** solo si coinciden. El código sirve para esta sesión. No lo confundas con un PIN permanente.
4. Mantén la radio cerca y completa el enlace con la app visible. Al terminar, desconecta la app, suelta el PTT y pulsa **Back** en la radio antes de volver a operar por antena.

La app permite ver el estado de la radio, seleccionar una memoria y sintonizar los VFO A y B. Los límites de recepción y transmisión dependen del equipo, de la banda y del modo. Algunas frecuencias del VFO solo admiten recepción.

## Tema de la aplicación

En **Ajustes (···) → Apariencia → Tema** puedes elegir **Genderfluid**, **Rosa claro**, **Oscuro** o **Del sistema**. Desde Rosa Link 0.1.0 (11) la aplicación recuerda la elección en el teléfono. El tema de la radio se elige por separado.

## Cascada RF y TETRA

A partir de Rosa 1.50d y Rosa Link 0.1.0 (10), elige **VFO A** o **VFO B** y abre **Frecuencia y modo**. TETRA TMO recibe en red y TETRA DMO en modo directo. Ambos son solo de recepción. El audio compatible en claro se reproduce en el altavoz del Radtel y requiere tablas de voz instaladas localmente. Una señal intensa por sí sola no confirma sincronía ni voz.

Pulsa **Cascada RF** para barrer 35 frecuencias con paso de 12,5 o 25 kHz. El nivel de señal en dBm es aproximado. Las filas completas aparecen arriba y se desplazan hacia abajo. El barrido ocupa el receptor e interrumpe la escucha. Usa **Pausar y escuchar** o cierra la cascada para volver al centro. Si se pierde la conexión, la radio abandona el barrido tras dos segundos sin peticiones.

## Programar memorias

En **Canales** elige una memoria para editarla o una posición libre. El formulario se adapta al modo, incluido YOURCALL de ocho posiciones en D‑STAR. Comprueba los cambios y envíalos. La radio exige una pulsación física de **#** para guardar. **Back** cancela. Tras la confirmación, Rosa Link relee el registro de 128 bytes. Si se pierde la conexión durante el guardado, vuelve a leer la memoria antes de repetirlo. Conserva una copia de seguridad del perfil.

Para un repetidor, desactiva **Solo recepción**, activa **Separar RX y TX** e introduce la frecuencia de transmisión de la radio en MHz. Ambas frecuencias deben estar en la misma banda (136–174 o 400–480 MHz) y usar pasos de 10 Hz. En simplex deja **Separar RX y TX** desactivado para que la transmisión siga a la recepción. Elige **Potencia** baja, media o alta en cada memoria.

Rosa 1.47t añade frecuencias separadas para M17, P25 convencional, YSF DN y VW y D‑STAR. FM, DMR, DMR invertido y NXDN48/96 ya admitían esa opción. Desde la 1.47t se aplica la potencia de la memoria también en digital. En versiones anteriores la potencia digital se ajusta en la radio. Para configurar una frecuencia TX distinta en el VFO usa **\* → 9** en la radio con Rosa 1.47t.

## Voz DMR por internet

Enlaza la Radtel con **\* → 0** y confirma en la radio el código que muestra el teléfono. En **DMR** selecciona la red y revisa el ID de la Radtel.

- **BrandMeister** usa Terminal ODTP de forma predeterminada en `3102.master.brandmeister.network`, UDP `54006`. Para la primera prueba selecciona **Privada → 9990**. Usa tu ID registrado de siete cifras y la clave de seguridad de hotspot de SelfCare. En ODTP no se usan el sufijo ESSID, la ranura ni el código de color. Evita mantener varias sesiones ODTP con el mismo ID.
- **TGIF** utiliza Homebrew en `tgif.network`, UDP `62031`. Elige destino, ranura, color y un sufijo libre. Si también usas un Pi-Star con esa red, selecciona un sufijo distinto.

**Servidor y conexión** permite ajustar el servidor y puerto. Si tu servidor de BrandMeister requiere Homebrew, puedes elegirlo ahí. La app nunca cambia de protocolo ni reenvía tu clave a otro servidor por su cuenta. **Restablecer servidor** recupera los valores recomendados para la red seleccionada.

Introduce la clave de hotspot en el teléfono. Si eliges guardarla, la app usa el almacén seguro del sistema después de confirmar la sesión con la red y la radio. Para recuperar o borrar una clave anterior, primero elige el mismo protocolo, servidor, puerto e ID de conexión. Una clave guardada para Homebrew no se transfiere automáticamente a ODTP.

Espera a que la radio indique **Internet · Sin RF**. El PTT y el micrófono internos envían voz DMR por Bluetooth y el teléfono la dirige al servidor. El audio de vuelta se reproduce en la radio. Este modo mantiene apagada la transmisión por antena y no requiere el micrófono del teléfono. El tráfico de voz DMR por UDP carece de cifrado extremo a extremo. El servidor recibe el identificador, los datos de conexión y la voz que envíes. Usa servidores de confianza. Una pérdida de enlace interrumpe la sesión.

### Continuidad del audio recibido

Rosa Link 0.1.0 (11) da margen al último paquete de voz si el aviso de fin llega primero. En ODTP espera hasta 60 ms cuando hay huecos al final. En Homebrew acepta los paquetes de esa llamada que aún caben en la cola de reproducción.

Con Rosa 1.50e, si se pierde un paquete de 60 ms entre bloques de voz, la aplicación adelanta el siguiente y conserva su número de secuencia. Así la radio puede suavizar el hueco sin acortar la frase. El indicador de pérdidas sigue contabilizando el paquete ausente. No se pueden reconstruir las palabras perdidas. Los equipos con firmware anterior o desconocido conservan el relleno con silencio. El envío de voz sigue requiriendo el PTT físico.

### Si el servidor rechaza el registro

La compilación 4 anuncia un terminal simplex DMO. El registro Homebrew usa 438.800 MHz como referencia virtual de entrada y salida. Ese valor no modifica la sintonía ni la potencia de la Radtel. La ranura de voz TS1 o TS2 y el código de color se seleccionan por separado en **Servidor y ranura**.

Si el registro se detiene, comprueba el servidor y el sufijo. Elige un sufijo distinto del de cualquier otro hotspot conectado a la misma red con tu ID. La respuesta `MSTNAK` tras `RPTC` indica un rechazo al registrar el terminal una vez aceptada la autenticación. `MSTCL` indica que el servidor cerró la sesión. En ambos casos se puede reintentar sin volver a enlazar por Bluetooth. Si necesitas ayuda, incluye la versión, la red, la ranura y el código que ves. Conserva la clave en el teléfono.

## Segundo plano

Después de confirmar la conexión, puedes cambiar de app o bloquear la pantalla. El enlace Bluetooth, la transferencia SSTV y la sesión DMR continúan mientras el sistema lo permita. Al volver se consulta el estado de la radio. La búsqueda y el emparejamiento necesitan la app visible.

- **Android** mantiene un servicio de dispositivo conectado solo durante el enlace. Si permites notificaciones, puedes volver desde el aviso de Rosa Link. El servicio mantiene disponible el procesador con la pantalla apagada y puede aumentar el consumo. Para detenerlo pulsa **Ajustes → Desconectar radio**.
- **iPhone** puede recibir eventos Bluetooth en segundo plano. iOS puede suspender los temporizadores y el tráfico de internet durante la inactividad. Si la Radtel indica **Sin enlace**, suelta el PTT y vuelve a emparejar desde **Back → * → 0**.

Cerrar la app por la fuerza o perder el enlace termina la sesión. No hay reconexión ni transmisión automática.

## Fotos SSTV

Elige una foto y revisa el encuadre y la etiqueta antes de transferirla. Robot 36 usa **320 × 240** píxeles y PD120 **640 × 496**. El redimensionado y la compresión se hacen en el teléfono. La imagen preparada se transfiere a la RAM de la radio.

1. Desconecta la red DMR si está activa. En **SSTV**, si partes de un canal digital, revisa la frecuencia y pulsa **Preparar FM en VFO**. Elige una frecuencia autorizada desde 144 MHz hasta menos de 148 MHz. Se cambia el VFO sin editar canales. Robot 36 y PD120 requieren FM simplex.
2. Pulsa **Pasar a la Radtel** y espera a que la radio confirme la foto. Comprueba que la transmisión esté habilitada, sin desplazamiento ni scrambler. Si hay un límite de transmisión, debe cubrir al menos 38 s para Robot 36 o 128 s para PD120.
3. Solo con el canal libre y autorizado, suelta ambos PTT y pulsa **#** en la radio. Antes de que pasen 15 s, mantén pulsado el PTT principal hasta el 100 %. La radio usa potencia baja. Mantén el teléfono cerca de la radio. Soltar el PTT detiene el envío.
4. Pulsa **Terminar** o **Descartar en la radio**, según corresponda. En la misma sesión, usa **Volver** para recuperar el VFO y el canal anteriores antes de desconectarte. Si se interrumpe Bluetooth, comprueba la sintonía en la radio.

Para volver a hablar por antena, pulsa **Radio → Desconectar para usar el PTT** y vuelve con **Back** en la Radtel con el PTT suelto. El control por Bluetooth bloquea el PTT de voz por antena. La aplicación no puede activar el transmisor a distancia.

## Desarrollo y verificación

Usa Flutter 3.44.1 con los SDK de las plataformas que necesites. Desde la raíz del repositorio ejecuta

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test --no-pub
flutter run
```

Las pruebas incluyen la comparación de 128 ráfagas DMR con vectores de referencia, servidores locales de ODTP y Homebrew, eco y grupos, sesiones de enlace simuladas, edición con confirmación, imágenes SSTV y tamaños de pantalla variados. Usan datos ficticios. Las pruebas de banco no garantizan acceso a una cuenta o un servidor en particular. No publiques perfiles, direcciones de dispositivos, credenciales ni fotos personales en incidencias.

Para iOS se compila en el flujo manual de GitHub Actions con Xcode 26. La firma y la entrega a TestFlight se hacen por separado. Para Android, una compilación de distribución puede usar un almacén local con alias `rosa-link` a través de las variables `ROSA_ANDROID_KEYSTORE` y `ROSA_ANDROID_PASSWORD`. Mantén todo el material de firma fuera del repositorio.

### Publicar el APK en Releases

El flujo manual **Rosa Link Android** compila la revisión de `main` indicada en GitHub, ejecuta las pruebas y entrega un archivo temporal sin firmar. La firma se hace en el equipo del responsable de la distribución. La clave privada permanece fuera de GitHub.

1. Actualiza la versión y el número de compilación de `pubspec.yaml` y sube los cambios a `main`. Cada APK publicado debe usar un número de compilación mayor.
2. Prepara Python 3.10 o posterior, Git, GitHub CLI autenticado, Java 17 y Android Build Tools 36.0.0. Define `JAVA_HOME` y `ANDROID_BUILD_TOOLS`, este último con la carpeta que contiene `aapt` y `zipalign`. Carga las dos variables de firma indicadas arriba desde un almacén local seguro.
3. En una copia limpia de `main`, ejecuta `python tool/publish_android.py --publish notas.md` con las notas de la versión. El comando espera a que finalice el flujo, valida la revisión, el paquete, las arquitecturas y la firma. Después carga el APK y la suma SHA-256 en un borrador y comprueba ambos archivos antes de publicarlo como `vVERSIÓN-NÚMERO`.

Para generar solo los archivos locales en `build/release`, omite `--publish notas.md`. Si el flujo ya terminó, indica el número de ejecución, por ejemplo `python tool/publish_android.py 123456 --publish notas.md`. Conserva una copia segura del almacén de firma para que las actualizaciones futuras usen el mismo certificado.

## Licencia y créditos

Rosa Link se distribuye bajo GPLv3 o posterior. La codificación de ráfagas DMR se adaptó a Dart a partir de Rosa, basada en el firmware de Hertzz58 para RT-950 Pro. Para la interoperabilidad de ODTP se consultaron las [definiciones de REWIND de BrandMeister](https://github.com/BrandMeister/DigestPlay/blob/master/Rewind.h), [pyspot_rx](https://github.com/abo4/pyspot_rx), [DroidStar DMR](https://github.com/rohithzmoi/Droidstar-DMR) y [dmr-rewind](https://github.com/swiftraccoon/kenwood/tree/main/dmr-rewind). Consulta [LICENSE](LICENSE). Este proyecto es independiente de Radtel, BrandMeister y TGIF.

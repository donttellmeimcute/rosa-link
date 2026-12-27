# Privacidad de Rosa Link

**Vigente desde el 27 de diciembre de 2026** · Rosa Link 0.1.0 (11) · iPhone y iPad

Rosa Link permite controlar una radio Radtel RT-950 Pro por Bluetooth. El proyecto independiente Rosa Link no administra cuentas de usuario ni opera un servidor que reciba tu perfil de radio, tus fotos o tu voz. Puedes usar las funciones de control local sin entrar en una red DMR.

## Qué ocurre en tus dispositivos

- **Bluetooth.** Con tu permiso, la app busca radios cercanas, muestra información de los equipos detectados y se comunica con el que eliges. Consulta la configuración, el indicativo, el ID DMR, los canales y el estado de la radio para mostrar y editar esos datos. Confirma el código de sesión en la radio solo si coincide en ambas pantallas.
- **En segundo plano.** Mientras mantienes el enlace activo, iOS puede permitir que continúen la comunicación Bluetooth, la transferencia de una imagen o la sesión de voz. Para cerrarlo usa Ajustes → Desconectar radio. También puedes retirar el permiso de Bluetooth en Ajustes de iOS.
- **Fotos.** Si eliges una imagen para SSTV, se procesa en el dispositivo. Al pulsar «Pasar a la Radtel», la imagen preparada y la etiqueta que incluyas se envían a la memoria de la radio, no a un servidor de Rosa Link. Una transmisión posterior desde la radio puede ser recibida y grabada por terceros. Usa «Descartar en la radio» para retirar la imagen preparada cuando esa opción esté disponible.
- **Preferencias y claves.** La selección de tema se conserva en el dispositivo. Si eliges guardar una clave de hotspot, la app utiliza el almacenamiento seguro del sistema. Puedes quitarla en DMR con «Olvidar clave», eligiendo el mismo servidor, protocolo, puerto e identificador que utilizaste al guardarla. Esto no elimina tu cuenta en la red DMR.
- **Canales.** Los cambios confirmados físicamente quedan en la radio hasta que vuelvas a editarlos o los elimines en el equipo. Borrar la app no borra las memorias de la radio.

## Si utilizas voz DMR por internet

Al conectarte voluntariamente a BrandMeister, TGIF u otro servidor configurado por ti, el dispositivo se comunica directamente con ese operador. Según el protocolo, el servidor recibe la dirección de red, los identificadores de estación y destino, el indicativo, datos de autenticación y, al usar el PTT, la voz digital procedente de la radio. Rosa Link no usa el micrófono del teléfono. La app no solicita la ubicación GPS para esta función.

El tráfico DMR no tiene cifrado de extremo a extremo. Las transmisiones y los datos de actividad pueden ser accesibles para otros usuarios. Cada operador decide qué registra, cuánto tiempo lo conserva y cómo tramita solicitudes de acceso o eliminación. Consulta al operador antes de conectarte. Desconectar la sesión detiene el flujo de voz y no elimina registros que ya tenga un tercero.

## Datos del proyecto y contacto

Rosa Link no incorpora publicidad, seguimiento entre apps ni servicios de analítica del desarrollador. El proyecto no vende datos ni mantiene un historial remoto de tus sesiones. Los datos que decidas enviar al solicitar ayuda se rigen por el canal que utilices.

Para consultas sobre privacidad, usa el contacto de la ficha de App Store o el [soporte del proyecto](https://github.com/donttellmeimcute/rosa-link/blob/main/SUPPORT.md). Los reportes de GitHub son públicos. No incluyas claves, códigos, datos personales, grabaciones ni copias de perfiles. Si la duda afecta a datos conservados en una red DMR, contacta directamente con su operador.

---

## Privacy summary in English

Rosa Link is an independent Bluetooth LE controller for the RT-950 Pro. No Rosa Link account is required. The developer does not operate a backend for radio profiles, voice or photos, and the app has no advertising or developer analytics. Bluetooth is used for discovery and communication with the selected radio, including an active connection in the background when iOS permits. Disconnect in Settings or revoke Bluetooth permission in iOS.

Photos selected for SSTV are processed locally and sent to the paired radio only on request. Over-the-air transmissions may be received or recorded by others. Confirmed channel changes remain on the radio. The app stores your theme locally and optionally saves hotspot credentials in system secure storage. Select the matching login configuration and use “Olvidar clave” to remove a saved credential.

If you choose to connect to an independent DMR network, that operator receives connection data, station and destination identifiers, authentication information and radio voice traffic as applicable. The phone microphone is not used. DMR voice is not end-to-end encrypted. Contact your chosen operator about its retention practices and deletion requests. For app privacy questions, see [support](https://github.com/donttellmeimcute/rosa-link/blob/main/SUPPORT.md). Never post personal information or credentials in a public issue.

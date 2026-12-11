# RutaRentable (iOS · Full Swift)

App 100% nativa en **Swift + SwiftUI** para conductores de Uber, DiDi e inDrive en iPhone (iOS 17+).

## Diferenciadores clave
1. **Filtro estricto por sector (< 2 ms, 100% offline):** elige exactamente en qué sectores quieres trabajar (precargada con sectores de Cartagena y extensible a cualquier ciudad/barrio) y marca sectores vetados que se rechazan automáticamente aunque paguen alto.
2. **Rentabilidad neta real (sin perder dinero):** descuenta costo real por km (gasolina + desgaste + mantenimiento) y comisión de inDrive, validando ganancia neta, `$/km` neto, `$/hora` neto, tarifa mínima y recogida máxima.
3. **Motor ultrarrápido (< 0.3s):** arquitectura de 4 binarios nativos (igual que apps líderes en App Store):
   - `RutaRentable`: app principal SwiftUI (Radar, Sectores, Rentabilidad e Historial + Simulador).
   - `BroadcastExtension`: extensión **ReplayKit + Apple Vision OCR por zonas** optimizada (< 35 MB RAM): `.fast` solo sobre la tarjeta, `.accurate` como respaldo, detector de cambios por bloques y parser por posición fija (`Shared/OfferCardParser.swift`).
   - `VerdictNotificationExtension`: tarjeta enriquecida de semáforo (**ACEPTA / REVISA / RECHAZA**) encima de Uber/DiDi/inDrive.
   - `RutaWidgetsExtension`: **Live Activity** (Dynamic Island y pantalla de bloqueo).

## Compilación de `.ipa` (desde Windows vía GitHub Actions)
Sube este repositorio a GitHub y ejecuta el workflow **iOS IPA (RutaRentable)** (`.github/workflows/ios-ipa.yml`): corre `swift test`, genera el `.xcodeproj` con XcodeGen y produce `ruta-rentable-unsigned.ipa` listo para firmar/instalar con Sideloadly o AltStore.

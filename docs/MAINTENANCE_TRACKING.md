# Mantenciones — tiempo operativo acumulado

Catálogo de Lomas Bayas:52equipos,44portátiles,6principales y2asociados, conservando03–09 y los sufijos12C/32A. No hay01,02,12simple,54ni55. Catálogo visible solo al seleccionar la compañía Lomas Bayas, con sesión de administrador de la mandante o administrador general. Otros usuarios no reciben acceso; escritura y lectura autorizadas también en servidor.

## Panel y fichas

Portátiles separadas en operativas/detenidas/sin estado, ordenadas numéricamente. Filtros por estado y tipo, búsqueda, alertas. Los desconocidos no se marcan activos ni detenidos por defecto. Tripper12C ytelescópica32A son asociados. Al final figuran los conjuntos30→31→32 y47→48→49. El botón de cambio registra seis estados en una única revisión, poniendo uno en servicio y deteniendo el otro; permite detener ambos. El servidor rechaza cualquier superposición temporal entre conjunto antiguo y nuevo, incluso en correcciones retroactivas.

Las fichas incluyen fecha de última ejecución por actividad, frecuencia, tiempo operativo acumulado, restante y estado de mantenimiento. Reactivar continúa; no reinicia contadores. Un equipo detenido conserva sus alertas por vencer/vencidas.

## Carga inicial y conteo

EL eléctrica84d, MO sistema motriz84d, ME mecánica56d, LP descansos de poleas28d, TT tensado transmisión28d, LR rodamientos56d. Son valores iniciales de portátiles. Principales y asociados permanecen sin frecuencia hasta configurarlas.

Carga las últimas fechas de ejecución y el inicio conocido del historial de estados. No asumir operación durante períodos desconocidos. Si la primera activación/detención registrada es posterior a la mantención, el sistema muestra Falta historial operativo. Para reconstruir el acumulado, registrar las activaciones y pausas anteriores. Una fecha ausente muestra Sin fecha registrada. Plan ausente muestra Sin frecuencia.

El contador suma tiempo transcurrido en intervalos operativo, dividido por86400000 (24h=1día); incluye sábados/domingos, no usa días hábiles. Las detenciones no se suman. Se muestran fracciones de día, con fechas enAmerica/Santiago y almacenamiento UTC, incluidos cambios de horario estacional. Ejemplo84d:40operativos+unmes detenido=40acumulados/44restantes. Tras reactivar y operar24h:41/43.

## Intervenciones y correcciones

Una mantención completa inicia nuevamente el contador únicamente de su actividad. Inspecciones y reparaciones parciales se guardan sin reset. Se permite intervenir un equipo detenido; el nuevo contador queda en0hasta que vuelva a operar. Fechas iniciales son referencias reales de la última ejecución previa al módulo.

Registro: actividad, fecha/hora, tipo, responsable, observaciones, hasta3evidencias JPG/PNG/WEBP/PDF de5MB cada una. Originales nuevos en el disco autorizado mediante conector4; lectura autorizada desde ese disco. El bucket privado acr-maintenance-evidence queda solo para referencias anteriores, si existieran. No se borra evidencia histórica automáticamente.

Editar eventos mantiene su identidad y exige motivo mínimo10caracteres. No se eliminan eventos ni equipos con historial mediante esta API. Auditoría guarda usuario, fecha, operación, motivo y estados antes/después. Interfaz muestra últimas50revisiones, la base conserva todas. La planificación puede corregirse sin cambiar intervenciones. La alerta amarilla representa10doperativos restantes o menos; roja llega a0o menos.

Informe horizontal imprimible aPDF para el equipo abierto o el conjunto de equipos filtrados. Incluye estado, actividad, última fecha, frecuencia, acumulado, restante y notas de intervenciones individuales. Demostración solo en memoria y claramente marcada; no guarda fechas, estados ni pruebas en datos reales. Las evidencias solo se adjuntan en modo real.

## Persistencia e integración

Nuevas tablas acr_maintenance_workspaces/acr_maintenance_audit, RPC acr_save_maintenance, revisiones optimistas y bloqueo transaccional por compañía. JSON por compañía para primeras escalas de uso, con límite de4MB; evidencias no se almacenan en elJSON. Puede normalizarse por evento si el volumen crece. El conector4 archiva versiones JSON de estos datos y los archivos del módulo, según el apartado siguiente. No modifica campañas de chancadores ni investigaciones.

## Verificación y reversión

Tests de modelo:52códigos,frecuencias,pausas,reactivaciones,finesdesemana,fracciones,datos desconocidos,resets,correcciones yconjuntos. TestsDOM:inventario realvacío,cargainicial,estado,intervenciones,edición,erroresqueconservanformulario,PDF,demostraciónaislada,roles ycompañías. SQL conROLLBACK:roles,RLS,almacenamiento,intervalos,identidad,auditoría,conflictos yconjuntosexcluyentes.

Base anterior:afd16c50c9c267e3fb05917f6de9be0560e678e3. Rama de respaldo backup/before-maintenance-module. Revertir incorporación visual mantiene datos; no borrar tablas,bucket ni archivos privados como parte de la reversión. Las tablas y funciones nuevas son independientes de módulos anteriores.


Alerta preventiva actualizada: amarillo para 0 < restante <= 10 días operativos; rojo para restante <= 0. Tarjetas resaltadas con actividad y texto explícito, lista de próximas intervenciones/vencidas y contadores por equipo. Ficha e informe usan el mismo criterio. La demostración incluye una eléctrica con10drestantes en03, motriz con7den04 y tensado vencido1den06. No modifica estados ni fechas reales.


## Archivo en disco — conector4

El módulo usa ahora acr_maintenance_files como índice y el conector4 para escribir originales en la carpeta autorizada de Windows: ACR_Mantenciones/<equipo>/AAAA/MM/<versión>/<huella>/archivo.ext. No crea una carpeta arbitraria fuera de esa raíz. No modifica los archivos previos de protocolos/procedimientos/informes.

Cada guardado de datos de control genera una versión JSON del estado de mantenciones, con todas las intervenciones, estados y planes. El informe que abre la aplicación se archiva como HTML imprimible aPDF. Las evidencias nuevas se transfieren y verifican en disco antes de vincularse a la intervención. No se crean nuevos objetos en el bucket de Storage de mantenciones. Las referencias antiguas, si existieran, siguen siendo legibles sin borrarlas; al iniciar esta integración no había evidencias ni espacios de mantenciones reales para migrar.

En nube permanecen los registros de control necesarios para interfaz, alertas, autorizaciones y auditoría, además del índice de archivos. Los binarios usan buffers temporales: se eliminan al escribir y leer de vuelta correctamente; el GC vence transferencias a24h y lecturas a15min, cada5min. Límite10MB por archivo,32MB temporales por compañía y100trabajos pendientes. Si se llena la cola, el dato de control se conserva pero el estado de archivo local queda sin confirmación y puede reenviarse. El borrado temporal no toca el disco local.

Publicación de la web no actualiza automáticamente el programa de Windows. Para activar, descargar ACR_Conector_Local_V4.zip, detener la versión3conCtrl+C, extraerTODOy ejecutarINICIAR_CONECTOR.cmd con la misma cuenta. ReutilizaDPAPI,token y carpeta existentes; si la vinculación venció, generar un código nuevo. La web muestra conector4pendiente hasta que reciba su heartbeat. No afirma guardadoen disco si está pendiente, vencido o fallido. El PC/servidor y conector deben permanecer encendidos para guardar y recuperar. La recuperación viene del disco, con integridad verificada, no de un original binario conservado en nube.

La versión JSON permite conservar registros e historial en el tiempo. No sustituye una estrategia de respaldo del propio disco duro: la interfaz no borra originales locales ni realiza restauraciones automáticas de una versiónJSONsobre datos actuales. El índice conserva metadatos de archivos expirados/error para identificar pendientes. Las pruebas del relé, del runtime deWindows en carpetas temporales y del backend no se ejecutan sobre el disco real del usuario.


## Identificación SAP y tipo — 20/12/2026

Catálogo ampliado a54equipos:46portátiles,6principales,2asociados. La tabla entregada por el administrador identifica53equipos con tipo, SAP yTAG;12Cse conserva sin clasificación niSAPconfirmados. Se incorporan54y55sin crear estados ni intervenciones supuestas. SUPER RAM(A), SUPER RAM(TFE), SUPER RAM, RAM yESTÁNDARse mantienen separados. Tipo/SAP/TAGaparecen en tarjeta, ficha e informe; búsqueda por cualquiera de esos datos y filtro de tipo independiente del grupo y del estado. Las claves de historial existentes se conservan. El conectorV4incluye rutas para54/55; descargar elZIPactualizado si se usará evidencia local en esos dos equipos.

## Línea de portátiles

Subvista Configuración de línea: posiciones ordenadas, agregar operativas sin asignar, quitar/reemplazar, arrastrar o mover mediante botones/select. Tipo, TAG y SAP conservan identidad. La selección del conjunto final no altera estados operativos; requiere sus tres equipos operativos. Portátiles detenidas o sin estado no se asignan; una detención posterior conserva su posición con advertencia. No se adivina posición ni se llenan datos reales desde la demostración.

Distribuciones append-only en payload.lineHistory de la compañía, con revisión optimista y permisos existentes. La base asigna fecha, responsable eIDdeusuario, valida unicidad y pertenencia al catálogo y no permite borrar/editar versiones anteriores. Correcciones son nuevas distribuciones. Cada guardado sigue produciendo la versiónJSONlocal del módulo; informes HTMLde distribuciones guardadas se archivan mediante el conectorV4existente, sin actualización del ejecutable. Borradores y demostración no se archivan en disco. La vista muestra las últimas20distribuciones y conserva el historial completo. Informe horizontal incluye posición/tipo/TAG/SAP/conjunto/observaciones. Reproduce la distribución guardada, sin certificar el estado actual. La demostración tiene seis posiciones y el conjuntoantiguo; salir descarta pruebas y recarga datos reales. La versión inicial mantiene una línea por compañía.


## Detenciones de línea

Subvista Detenciones de la línea: inicio real, término previsto opcional, motivo y equipos afectados. Se propone la formación vigente y el conjunto final, con selección ajustable. Para una parada anterior se verifica la selección. Un intervalo abierto pausa el conteo hasta registrar su término real; no se programa una reactivación automática. Horas parciales cuentan como fracciones de24h. Intervalos superpuestos se descuentan una vez, únicamente donde existía tiempo operativo conocido.

Los intervalos canónicos se guardan en payload.lineStops. M.forAssetaplica pausas derivadas no enumerables al modelo; no se guardan copias derivadas dentro de cada equipo. Los estados individuales originales se conservan. Cerrar una pausa no reactiva un equipo detenido por otro motivo ni reinicia actividades. Nuevas distribuciones no pueden asignar equipos bajo pausa activa. Registrar mantenimiento completo durante una pausa reinicia solo esa actividad y su nuevo conteo espera operación efectiva.

La API existente valida permisos/compañía/revisión. El backend valida fechas/catálogo/IDs; autor y timestamps de registro se asignan en servidor. No se borran paradas; las correcciones requieren motivo mínimo10caracteres. El cierre inicial permite registrar el regreso sin motivo de corrección adicional. Auditoría conserva diferencias antes/después. El respaldo JSONdel conector único incluye estas paradas automáticamente. La demostración tiene una parada cerrada de48horas y los cambios de prueba no salen de memoria.

El informe de mantenciones incluye las detenciones de los equipos consultados: inicio, término real, selección y motivo.

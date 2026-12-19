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

Registro: actividad, fecha/hora, tipo, responsable, observaciones, hasta3evidencias JPG/PNG/WEBP/PDF de5MB cada una. Bucket privado acr-maintenance-evidence; lectura mediante sesión del administrador, sin URL pública. La plataforma descarga la evidencia al verla. Si un archivo se cargó pero falla la posterior escritura del evento, puede permanecer un objeto privado no vinculado; no se borra evidencia histórica automáticamente.

Editar eventos mantiene su identidad y exige motivo mínimo10caracteres. No se eliminan eventos ni equipos con historial mediante esta API. Auditoría guarda usuario, fecha, operación, motivo y estados antes/después. Interfaz muestra últimas50revisiones, la base conserva todas. La planificación puede corregirse sin cambiar intervenciones. La alerta amarilla representa10doperativos restantes o menos; roja llega a0o menos.

Informe horizontal imprimible aPDF para el equipo abierto o el conjunto de equipos filtrados. Incluye estado, actividad, última fecha, frecuencia, acumulado, restante y notas de intervenciones individuales. Demostración solo en memoria y claramente marcada; no guarda fechas, estados ni pruebas en datos reales. Las evidencias solo se adjuntan en modo real.

## Persistencia e integración

Nuevas tablas acr_maintenance_workspaces/acr_maintenance_audit, RPC acr_save_maintenance, revisiones optimistas y bloqueo transaccional por compañía. JSON por compañía para primeras escalas de uso, con límite de4MB; evidencias no se almacenan en elJSON. Puede normalizarse por evento si el volumen crece. No se copia automáticamente este módulo ni sus archivos al conector Windows de informes/protocolos. No modifica campañas de chancadores ni investigaciones.

## Verificación y reversión

Tests de modelo:52códigos,frecuencias,pausas,reactivaciones,finesdesemana,fracciones,datos desconocidos,resets,correcciones yconjuntos. TestsDOM:inventario realvacío,cargainicial,estado,intervenciones,edición,erroresqueconservanformulario,PDF,demostraciónaislada,roles ycompañías. SQL conROLLBACK:roles,RLS,almacenamiento,intervalos,identidad,auditoría,conflictos yconjuntosexcluyentes.

Base anterior:afd16c50c9c267e3fb05917f6de9be0560e678e3. Rama de respaldo backup/before-maintenance-module. Revertir incorporación visual mantiene datos; no borrar tablas,bucket ni archivos privados como parte de la reversión. Las tablas y funciones nuevas son independientes de módulos anteriores.


Alerta preventiva actualizada: amarillo para 0 < restante <= 10 días operativos; rojo para restante <= 0. Tarjetas resaltadas con actividad y texto explícito, lista de próximas intervenciones/vencidas y contadores por equipo. Ficha e informe usan el mismo criterio. La demostración incluye una eléctrica con10drestantes en03, motriz con7den04 y tensado vencido1den06. No modifica estados ni fechas reales.

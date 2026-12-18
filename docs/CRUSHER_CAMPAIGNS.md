# Campañas y desgaste

Nueva sección para administradores generales y administradores aprobados de la compañía mandante. Usuarios y administradores exclusivos de subcontratistas no reciben acceso. Tanto SELECT como escritura se autorizan en servidor; cada equipo queda separado por compañía. No modifica investigaciones, protocolos ni sus archivos.

## Inicio

En Empresas selecciona la compañía; abre Campañas y desgaste. Los cinco equipos tienen datos reales inicialmente vacíos. «Ver demostración» funciona solo en memoria y se identifica expresamente: no escribe en Supabase. Instala campañas, completa el registro diario o descarga la matriz XLSX. Fechas y horas en America/Santiago.

MK2: poste/manto y cóncavas tienen campañas independientes. Finalizar un poste conserva las cóncavas; el nuevo poste comienza en cero. El intervalo de producción se atribuye por su fecha/hora de cierre: instalación < registro <= finalización. Para jornadas que atraviesen un cambio, dividir la producción en registros antes/después del cambio. No repartir automáticamente un total diario sin evidencia.

La escala MK2 es 0–100%; 25% de entrada, 50% actual y retiro recomendado 93% significan 50% utilizado, 43 puntos disponibles hasta retiro y 7 puntos de reserva. Symons/MP: desgaste = altura inicial - altura actual; disponible = recorrido recomendado - desgaste. Setting operativo en mm es independiente de la altura de desgaste. Los límites reales son configurados por Confiabilidad.

El promedio es el avance entre primera y última medición del tramo, dividido por días calendario. Las disminuciones inesperadas o ajustes mecánicos reinician el tramo; sin tendencia positiva no se inventa proyección. Una proyección no constituye aprobación de operación hasta la fecha estimada.

Tonelaje = suma de registros reales. Se escribe una sola vez por período de producción y alimenta los componentes instalados en ese intervalo. Una medición adicional sin producción lleva 0 t. Para registros existentes, la corrección reemplaza la fecha/hora exacta y recalcula; Excel omite duplicados y pide revisión antes de confirmar. Fechas duplicadas dentro del mismo archivo se rechazan. Campañas finalizadas y sus registros quedan congelados. Bloqueo transaccional y revisión optimista rechazan sobrescrituras concurrentes.

## Matriz

Una hoja, siete columnas: fecha_hora_chile (texto AAAA-MM-DD HH:MM), medicion (% MK2, mm Symons/MP), setting_mm (opcional en Symons/MP), tonelaje_t, elaborado_por, tipo (measurement/adjustment), observaciones. Valores sin fórmulas ni separadores de miles. Se importa XLSX o CSV, hasta 5 MB y 2.000 filas por carga. El procesamiento del archivo ocurre en el navegador; se guardan registros estructurados en nube. El Excel original no se archiva automáticamente en el servidor Windows. Exportación de registros a XLSX y respaldo completo JSON.

Tres compromisos por campaña: límite/perfil (Confiabilidad), disponibilidad de manto (Bodega), ventana (Planificación). Colores según fecha local; cumplido solo con confirmación manual. Informe horizontal imprimible a PDF, autor editable, sin revisor, logotipo de la mandante, histórico, proyección, registros y compromisos. Comparación de dos campañas con sus valores acumulados.

## Persistencia / reversión

Tablas nuevas acr_crusher_workspaces y acr_crusher_audit. RPC acr_save_crusher_workspace con validación, organización, revisión y actor de sesión. Registra cambios de revisión y actor en auditoría sin exponer credenciales. No se almacenan pruebas ficticias: fixtures SQL se ejecutan en transacción con ROLLBACK.

Para ocultar/revertir la funcionalidad: revertir el commit de incorporación en GitHub y desplegar. Mantener las tablas para conservar cualquier dato real que haya ingresado después; no borrarlas como parte de la reversión visual. Base anterior: 2f59f367c9a8719030a9f543fe58f4d4a626469d. Rama de respaldo: backup/before-crusher-campaigns-20261218.

## Validación

Tests de fórmulas, porcentajes, fechas Chile y DST, deduplicación, corrección y conservación de componentes; pruebas DOM de integración, demostración aislada, importación, informe y permisos; apertura de matriz con openpyxl. SQL tests/crusher-security.sql verifica RLS, roles, aislamiento, conflictos de revisión, rangos y congelamiento; finaliza con ROLLBACK.

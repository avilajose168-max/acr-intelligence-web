# Campañas y desgaste

Acceso exclusivo a administradores generales y administradores aprobados de la compañía mandante; autorización en servidor y separación por compañía/equipo. Demostración solo en memoria; nunca se escribe como dato real.

## Edición y trazabilidad

Cada registro diario tiene «Editar registro» en el historial, con páginas de 30 filas para acceder a registros antiguos. Se puede corregir fecha/hora Chile, medición, setting operativo, tonelaje, autor y observaciones. El registro se reemplaza, no se duplica. Fechas/hora coincidentes se rechazan.

Cada campaña tiene «Editar campaña» tanto en su tarjeta como en el historial. Permite corregir número, instalación, proveedor, perfil, altura de entrada y límite recomendado. Antes de guardar muestra los acumulados antes/después; las fechas no pueden crear solapamientos ni dejar producción sin una campaña de poste/revestimientos.

Corregir registros o datos de una campaña finalizada requiere motivo de al menos 10 caracteres. No se reabre ni cambia la fecha de cierre de una campaña finalizada desde este editor. La auditoría de servidor conserva antes/después, motivo, actor y fecha. El botón «Historial de cambios» consulta las últimas 50 revisiones del equipo, manteniendo todas en la base de datos. Los eventos anteriores a esta actualización pueden no tener detalle antes/después.

## Cierre

«Finalizar poste», «Finalizar cóncavas» o «Finalizar campaña» abre un formulario con fecha/hora, motivo (desgaste, falla, cambio preventivo, otro) y observaciones. Poste/revestimientos requieren medición real al retiro: setting % para MK2, altura mm para Symons/MP1000. La interfaz calcula avance o desgaste. Puede cerrarse anticipadamente por falla sin alcanzar el límite recomendado. Una campaña nueva comienza sin copiar tonelaje.

MK2: poste/manto y cóncavas son independientes. Cerrar el poste no cierra las cóncavas. Un registro de producción alimenta ambos intervalos activos; instalación < fecha de registro <= finalización. Si hay un cambio durante el día, repartir la producción antes/después con datos reales. El tonelaje siempre es suma de registros, no días × producción supuesta.

Escala MK2 0–100%; entrada25%, actual50%, recomendado93% = 50% utilizado, 43pp disponibles hasta recomendado, 7pp reserva. Symons/MP: desgaste = entrada − altura actual; disponible = recorrido recomendado − desgaste. Setting operativo mm es un dato separado. Ajustes mecánicos o cambios de sentido reinician el tramo de tendencia; sin avance positivo no se inventa proyección. Los límites son validados por Confiabilidad.

## Compromisos

Se conservan las tres tareas: límite/perfil (Confiabilidad), disponibilidad de manto (Bodega), ventana de mantenimiento (Planificación). «Editar / Observaciones» permite responsable, fecha, cumplimiento y texto adicional; notas en informe y auditoría. Los colores por fecha se calculan automáticamente; cumplido solo se confirma manualmente.

## Informes

Informe semanal horizontal con autor editable, sin revisor, logotipo de mandante, datos del período y observaciones. Una campaña finalizada muestra retiro y duración reales. Los informes con corte anterior al retiro no incorporan su medición futura.

Historial conserva A/B y añade últimas3,5,6 finalizadas o selección de1–12 campañas, siempre del mismo equipo y componente. Vista previa e impresión a PDF horizontal. Gráfico de tonelaje por campaña con setting final MK2 (%) y avance pp, o desgaste real al retiro Symons/MP (mm). Tabla: proveedor, perfil, fechas, duración, tonelaje, entrada, medición real de retiro, desgaste/avance, motivo y observaciones. Cóncavas se comparan por tonelaje/duración y no reciben un porcentaje de desgaste inferido del poste. Campañas antiguas sin retiro explícito muestran «Sin dato de retiro»; no se sustituye por el límite recomendado.

## Excel y persistencia

Matriz XLSX/CSV: fecha_hora_chile (texto AAAA-MM-DD HH:MM), medicion, setting_mm, tonelaje_t, elaborado_por, tipo (measurement/adjustment), observaciones. Máximo5MB y2000filas, valores sin fórmulas ni separador de miles. Revisión previa; duplicados existentes se omiten, duplicados internos se rechazan. Se guardan registros estructurados en Supabase; no se copia el Excel original automáticamente al servidor Windows. Exportación XLSX y respaldo JSON.

Tablas acr_crusher_workspaces/acr_crusher_audit. RPC transaccional con revisión optimista y bloqueo por equipo. RLS y privilegios impiden escritura directa. Migración de esta actualización: database/crusher-editing-and-retirement.sql. La migración base database/crusher-campaigns.sql debe ejecutarse primero en instalaciones nuevas.

## Verificación y reversión

Tests de modelo y DOM cubren fórmulas, fechas Chile, edición, duplicados, notas, cierre anticipado, comparación y reporte histórico. tests/crusher-security.sql usa fixtures con ROLLBACK y verifica aislamiento, permisos, motivo obligatorio y auditoría antes/después.

Base anterior a la edición: 3ff64624aea2599e47a3f787ff9b40ead3bd4f61. Revertir la interfaz conserva los datos. No borrar tablas ni auditoría; para restituir también el comportamiento anterior de escritura, revisar la función base en la migración anterior y su compatibilidad con datos ya corregidos. Mantener historial y datos reales.



Informe de campaña: acceso directo en ficha activa, panel de desgaste y campañas registradas (poste/revestimientos). Abre vista previa dentro de la aplicación, sin depender de popups, con impresión horizontal. Incluye desde instalación hasta retiro o corte actual y todos los registros del intervalo. El informe semanal por fechas sigue disponible. La selección respeta equipo/compañía; abrir no escribe ni cambia mediciones. Cóncavas conservan su resumen asociado en el informe del poste.



PDF en teléfono: vista previa incluye Descargar PDF, Compartir PDF y Abrir PDF, además de impresión de escritorio. jsPDF4.2.1se distribuye localmente con licenciaMIT. El PDF vectorial conserva métricas, gráfico, compromisos y registros con paginación horizontal. Se prepara antes del toque para conservar el gesto requerido por WebShare. Se detecta soporte de compartir archivos; si no existe, permanecen descarga y visor. Cerrar sesión, cambiar compañía o cerrar el informe libera su URLtemporal. Cancelar compartir no equivale a envío. La generación local no modifica datos ni afirma que exista copia en el servidor.



Cuarto compromiso: Evidencia de protocolos de asentamiento o metrología (keyprotocols), responsable inicialMantenimientoeditable. Los tres compromisos anteriores conservan su formato sin adjuntos. Se muestra para campañas existentes aunque todavía no haya registro persistido; Guardar compromisos lo guarda sin alterar los otros tres. Admite hasta cinco PDF/JPG/PNG/WEBP de10MBclasificados como Protocolo de asentamiento o Metrología. No se agrega tarea ni categoría de pruebas de asentamiento. Se usa el relé existente ACRMaintenanceDisk, equipmentGENERAL, evidence, en la carpeta compartida ACR_Mantenciones/GENERALdel conectorúnicoV4. No crea servidor, vinculación ni ejecutable nuevos. El original se enlaza solo después de verificación local; la nube conserva los metadatos. Backend valida organización, estado de archivo, propiedad de campaña/compromiso y conservación de adjuntos. Autor/fecha/nombre/MIMEprovienen del índice. Las referencias aparecen en auditoría e informe; originales descargables por separado. Cargar documentos no marca automáticamenteCumplido. Demostración no carga originales y editar/guardar preserva adjuntos.



Setting operacional: campo nullable initialSettingenmmpara la instalación del poste/revestimientos y settingenmmporregistro diario para los cinco chancadores, incluidos MK2. Registro manual, edición e importación de la columna existente setting_mmlo conservan. Puede registrarse solo apertura con medicionvacía ytonelaje0. No infiere apertura desde altura, porcentaje ni desgaste; valores anteriores ausentes muestranSinregistrar. El panel y el informe muestran entrada, último valor registrado y fecha; el corte del informe filtra las aperturas futuras aese corte. La apertura no modifica el cálculo de desgaste/proyección. Cóncavas no duplican la apertura del equipo; se usa la campaña del poste/revestimientos. No es una medición de granulometría ni una recomendación de CSS/OSS. La demostración utiliza valores supuestos. Ediciones de registros/campañas cerradas conservan el requisito de motivo y auditoría.



Ajuste de presentación: se elimina el setting operacional de entrada de formularios, panel e informe. Único valor visible: Setting operacional actual(mm), proveniente exclusivamente del último registro diario fechado de la campaña y respetando el corte del informe. Sin registros diarios se muestra Sinregistrar; el dato antiguo de instalación no se usa como respaldo del valor actual. Metadatos históricos ya guardados se conservan sin mostrarlos ni modificarlos. La altura de entrada para cálculo de desgaste se mantiene separada.

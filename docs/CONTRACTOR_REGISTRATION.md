# Incorporación a subcontratistas desde el registro

1. En la pantalla de ingreso o creación de cuenta, elegir **Pertenecer a una compañía registrada**.
2. Seleccionar la compañía mandante.
3. Seleccionar **Subcontratista / empresa ejecutora**, o dejar **Personal directo de la compañía mandante**.
4. En una cuenta nueva se puede solicitar el rol de usuario/supervisor o administrador. Cuando se selecciona una subcontratista, pedir administración se refiere solo a ella y no a la mandante.
5. El registro crea únicamente solicitudes pendientes. Los metadatos de Auth no conceden permisos. Una cuenta existente puede solicitar incorporación sin volver a registrarse ni cambiar sus permisos actuales.
6. Como administrador general, ir a **Empresas**, seleccionar la mandante y abrir **Subcontratistas → Solicitudes de incorporación a subcontratistas**. Revisar nombre, correo y empresa ejecutora. Elegir el rol definitivo y aprobar o rechazar.
7. **Aprobar** autoriza acceso a la plataforma, afiliación como usuario de la mandante y el rol elegido en la subcontratista. No convierte al solicitante en administrador de la mandante. **Rechazar** no concede permisos ni revoca por sí mismo otros accesos existentes.

Solo el administrador general puede resolver las solicitudes. Los administradores de mandante o de subcontratista no pueden saltarse una solicitud pendiente para conceder el acceso solicitado. Las asignaciones manuales anteriores se conservan.

El listado público de registro expone exclusivamente ID y nombre de subcontratistas activas de la compañía seleccionada. No publica logos, integrantes, solicitudes ni informes. Primero deben existir las subcontratistas en Empresas para que aparezcan al registrarse.

Validado: formularios reales de registro e ingreso con respuestas de prueba; protección contra respuestas tardías al cambiar de compañía; panel de aprobación con rol definitivo distinto del solicitado; permisos de Postgres con registros ficticios en transacciones ROLLBACK; metadatos falsificados, intentos de autoaprobación, acceso entre compañías y mantenimiento de permisos al volver a ingresar. No se crearon usuarios, asignaciones ni empresas reales para las pruebas.

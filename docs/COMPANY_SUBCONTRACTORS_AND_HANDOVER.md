# Inicio de falla, entrega de turno y subcontratistas

## Uso

- Registro de falla: la fecha y hora del evento completa el inicio de detención. Solo se ingresa el término para calcular las horas. Al editar registros antiguos con fechas distintas se conserva el inicio de detención documentado y se retiene la fecha anterior en `originalEventDatetime`.
- Entrega de turno: se seleccionan eventos por inicio de detención y se incorporan hora, equipo y descripción. En el espacio corporativo se suman los registros locales del propio autor identificados con esa compañía; no se publican automáticamente. Al guardar la entrega, ese detalle sí forma parte de ella y conserva una copia, incluso sin novedades adicionales. Los informes de otros autores requieren publicación corporativa y los permisos existentes.
- Empresas: seleccionar la mandante y abrir Subcontratistas. El administrador general crea/edita nombre y logo. Asigna por correo un usuario ya registrado y aprobado en esa mandante, con rol de administrador o miembro de la subcontratista.
- El administrador de subcontratista puede asignar usuarios ya aprobados en la mandante, consultar su propio equipo y sus informes. No recibe administración de la mandante ni de otras subcontratistas. Solo el administrador general asigna administradores o traslada usuarios entre subcontratistas.
- Registro de falla: seleccionar Empresa ejecutora / subcontratista. ACR/A3/5 Porqués identifican por separado mandante y ejecutora con sus logos. Al publicar, la base de datos comprueba la compañía y asignación y resuelve nombre y logo oficiales.

## Alcance

Se conserva el conector Windows V3 y el almacenamiento de protocolos. No se crean compañías, subcontratistas ni administradores reales como parte del despliegue. No se modifican masivamente las fechas de investigaciones anteriores.

## Validación

Pruebas de formulario, sincronización de fechas y 3,15 horas; inclusión sin duplicados de registros propios; guardado de entregas con detalle automático; formulario de subcontratistas y cambios de compañía durante cargas; permisos reales de Postgres/RLS, atribución de informes, aislamiento entre compañías, roles y revocación de afiliación. Las pruebas de SQL usan transacciones con ROLLBACK y datos ficticios.

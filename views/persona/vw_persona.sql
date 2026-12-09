CREATE OR ALTER VIEW per.vw_persona AS -- listado liviano: lo usan las búsquedas, contribuyentes y usuarios
SELECT p.id_persona,
       p.tipo_persona,
       td.codigo           AS cod_tipo_doc,
       td.nombre           AS tipo_documento,
       p.numero_documento,
       IIF(p.tipo_persona = 'N', CONCAT(CONCAT_WS(N' ', n.apellido_paterno, n.apellido_materno), N', ', n.nombres),
           j.razon_social) AS nombre_completo,
       p.activo
FROM per.persona p
         JOIN cat.tipo_documento_identidad td ON td.id_tipo_documento = p.id_tipo_documento
         LEFT JOIN per.persona_natural n ON n.id_persona = p.id_persona
         LEFT JOIN per.persona_juridica j ON j.id_persona = p.id_persona;
GO
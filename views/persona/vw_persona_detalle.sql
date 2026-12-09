CREATE OR ALTER VIEW per.vw_persona_detalle AS
SELECT p.id_persona,
       p.tipo_persona,
       p.id_tipo_documento,
       td.codigo           AS cod_tipo_documento,
       td.nombre           AS tipo_documento,
       p.numero_documento,
       IIF(p.tipo_persona = 'N', CONCAT(n.apellido_paterno, N' ', n.apellido_materno, N', ', n.nombres),
           j.razon_social) AS nombre_completo,
       n.apellido_paterno,
       n.apellido_materno,
       n.nombres,
       n.fecha_nacimiento,
       n.sexo,
       n.id_estado_civil,
       ec.nombre           AS estado_civil,
       n.fecha_fallecimiento,
       j.razon_social,
       j.nombre_comercial,
       j.id_tipo_entidad,
       te.nombre           AS tipo_entidad,
       j.fecha_constitucion,
       p.activo,
       p.creado_por,
       p.creado_en,
       p.modificado_por,
       p.modificado_en
FROM per.persona p
         JOIN cat.tipo_documento_identidad td ON td.id_tipo_documento = p.id_tipo_documento
         LEFT JOIN per.persona_natural n ON n.id_persona = p.id_persona
         LEFT JOIN cat.estado_civil ec ON ec.id_estado_civil = n.id_estado_civil
         LEFT JOIN per.persona_juridica j ON j.id_persona = p.id_persona
         LEFT JOIN per.tipo_entidad_juridica te ON te.id_tipo_entidad = j.id_tipo_entidad;
GO
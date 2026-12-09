CREATE OR ALTER VIEW seg.vw_usuario AS -- nunca expone password_hash
SELECT u.id_usuario,
       u.username,
       u.correo,
       u.id_persona,
       p.nombre_completo                    AS persona,
       p.numero_documento,
       (SELECT STRING_AGG(r.codigo, ', ') WITHIN GROUP (ORDER BY r.codigo)
        FROM seg.usuario_rol ur
                 INNER JOIN seg.rol r ON r.id_rol = ur.id_rol
        WHERE ur.id_usuario = u.id_usuario) AS roles,
       u.activo,
       u.bloqueado,
       u.intentos_fallidos,
       u.debe_cambiar_clave,
       u.ultimo_acceso,
       u.creado_en
FROM seg.usuario u
         LEFT JOIN per.vw_persona p ON p.id_persona = u.id_persona;
GO

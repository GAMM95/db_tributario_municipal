CREATE OR ALTER VIEW ubi.vw_sector AS
SELECT s.id_sector, s.nombre,
       s.id_distrito, d.ubigeo, d.nombre AS distrito,
       s.id_tipo_unidad_urbana, t.abreviatura AS abrev_tipo_unidad_urbana, t.nombre AS tipo_unidad_urbana,
       s.activo
FROM ubi.sector s
JOIN ubi.distrito d ON d.id_distrito = s.id_distrito
JOIN cat.tipo_unidad_urbana t ON t.id_tipo_unidad_urbana = s.id_tipo_unidad_urbana;
GO

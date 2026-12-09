CREATE OR ALTER VIEW ubi.vw_barrio AS
SELECT b.id_barrio, b.codigo, b.nombre,
       b.id_sector, s.codigo AS cod_sector, s.nombre AS sector,
       b.activo
FROM ubi.barrio b
JOIN ubi.sector s ON s.id_sector = b.id_sector;
GO
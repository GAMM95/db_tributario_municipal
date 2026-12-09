CREATE TYPE seg.CamposAuditoria AS TABLE
(
    Orden        INT           NOT NULL PRIMARY KEY,
    Campo        NVARCHAR(50)  NOT NULL,
    ValorAntes   NVARCHAR(MAX) NULL,
    ValorDespues NVARCHAR(MAX) NULL
);
GO

-- Según la acción:
--   I : solo ValorDespues (todos los campos)         D : solo ValorAntes (todos los campos)
--   U : ambos, únicamente los campos con cambio real (comparación binaria: detecta mayúsculas y acentos)
-- Si en una U nada cambió, devuelve NULL en ambas columnas.
CREATE OR ALTER FUNCTION seg.fn_ArmarAuditoria (@Accion CHAR(1), @Campos seg.CamposAuditoria READONLY)
RETURNS TABLE
AS
RETURN
(
    SELECT
        CASE WHEN @Accion = 'I' THEN NULL
             ELSE STRING_AGG(CONCAT(c.Campo, N': ', ISNULL(c.ValorAntes, N'(vacío)')), N' | ')
                  WITHIN GROUP (ORDER BY c.Orden) END AS ValorAntes,
        CASE WHEN @Accion = 'D' THEN NULL
             ELSE STRING_AGG(CONCAT(c.Campo, N': ', ISNULL(c.ValorDespues, N'(vacío)')), N' | ')
                  WITHIN GROUP (ORDER BY c.Orden) END AS ValorDespues
    FROM @Campos AS c
    WHERE @Accion <> 'U'
       OR (c.ValorAntes IS NULL AND c.ValorDespues IS NOT NULL)
       OR (c.ValorAntes IS NOT NULL AND c.ValorDespues IS NULL)
       OR c.ValorAntes COLLATE Latin1_General_100_BIN2 <> c.ValorDespues COLLATE Latin1_General_100_BIN2
);
GO
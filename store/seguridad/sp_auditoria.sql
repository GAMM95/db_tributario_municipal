/*==============================================================================
  1. AUDITORÍA CENTRALIZADA
     Valida que el contenido corresponda a la acción (I / U / D) y guarda cada
     columna con su tipo: JSON numérico, booleano o texto según la columna origen.
     En 'U' reduce ambos JSON a los campos que realmente cambiaron.
==============================================================================*/
CREATE OR ALTER PROCEDURE seg.sp_auditoria
    @Esquema  SYSNAME,
    @Tabla    SYSNAME,
    @PkValor  NVARCHAR(60),
    @Accion   CHAR(1),                          -- I, U o D
    @Usuario  INT = NULL,
    @Campos   seg.CamposAuditoria READONLY,
    @Ip       VARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Antes NVARCHAR(MAX), @Despues NVARCHAR(MAX);

    SET @Accion = UPPER(@Accion);

    IF @Accion IS NULL OR @Accion NOT IN ('I', 'U', 'D')
        THROW 50120, N'Acción de auditoría inválida (use I, U o D).', 1;
    IF @Esquema IS NULL OR @Tabla IS NULL OR @PkValor IS NULL
        THROW 50121, N'Esquema, tabla y clave del registro son obligatorios en la auditoría.', 1;
    IF NOT EXISTS (SELECT 1 FROM @Campos)
        THROW 50125, N'La auditoría requiere al menos un campo.', 1;
    IF @Accion = 'I' AND EXISTS (SELECT 1 FROM @Campos WHERE ValorAntes IS NOT NULL)
        THROW 50122, N'Auditoría I: no debe haber valores anteriores.', 1;
    IF @Accion = 'D' AND EXISTS (SELECT 1 FROM @Campos WHERE ValorDespues IS NOT NULL)
        THROW 50123, N'Auditoría D: no debe haber valores posteriores.', 1;

    SELECT @Antes = a.ValorAntes, @Despues = a.ValorDespues
    FROM seg.fn_ArmarAuditoria(@Accion, @Campos) AS a;

    IF @Accion = 'U' AND @Antes IS NULL
        RETURN;                                  -- sin cambios reales: no se registra nada

    INSERT seg.auditoria (esquema, tabla, pk_valor, accion, id_usuario, ip, datos_antes, datos_despues)
    VALUES (@Esquema, @Tabla, @PkValor, @Accion, @Usuario,
            ISNULL(@Ip, CONVERT(VARCHAR(45), CONNECTIONPROPERTY('client_net_address'))),
            @Antes, @Despues);
END;
GO
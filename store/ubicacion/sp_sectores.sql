CREATE OR ALTER PROCEDURE ubi.sp_sectores
    -- Tipo de operación
    @Tipo TINYINT,
    -- Parámetros de entrada
    @IdSector SMALLINT = NULL,
    @IdDistrito INT = NULL,
    @IdTipoUnidadUrbana TINYINT = NULL,
    @Nombre NVARCHAR(80) = NULL,
    @Activo BIT = NULL,
    @Usuario INT = NULL,
    @Mensaje NVARCHAR(500) = NULL OUTPUT,
    @Respuesta INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Mensaje = N'';
    SET @Respuesta = 0;

    DECLARE @Esquema SYSNAME = N'ubi', @Tabla SYSNAME = N'sector';
    DECLARE @PkValor VARCHAR(60), @Accion CHAR(1);
    DECLARE @Campos seg.CamposAuditoria;
    DECLARE @TranPropia BIT = 0;
    -- valores actuales (antes) y nuevos (después), con el texto legible de los catálogos
    DECLARE @DistritoActual INT, @DistritoTxtActual NVARCHAR(80), @TipoActual TINYINT, @TipoTxtActual NVARCHAR(50),
        @CodigoActual VARCHAR(6), @NombreActual NVARCHAR(80), @ActivoActual BIT;
    DECLARE @DistritoTxt NVARCHAR(80), @TipoTxt NVARCHAR(50), @ActivoNuevo BIT;
    DECLARE @Patron NVARCHAR(200);

    BEGIN TRY

        IF @Tipo IS NULL OR @Tipo NOT IN (1, 2, 3, 4, 5)
            THROW 50100, N'Tipo de operación inválido.',1;

        SET @Nombre = NULLIF(LTRIM(RTRIM(@Nombre)), N'');

        IF @Tipo IN (1, 2, 4, 5)
            AND NOT EXISTS (SELECT 1 FROM seg.usuario WHERE id_usuario = @Usuario AND activo = 1 AND bloqueado = 0)
            THROW 50101, N'Usuario no válido, inactivo o bloqueado.', 1;

        /********** TIPO 3: BUSCAR **********/
        IF @Tipo = 3
            BEGIN
                SET @Patron = IIF(@Nombre IS NULL, NULL,
                                  N'%' + REPLACE(REPLACE(REPLACE(@Nombre, N'\', N'\\'), N'%', N'\%'), N'_', N'\_') +
                                  N'%');

                IF NOT EXISTS (SELECT 1
                               FROM ubi.vw_sector v
                               WHERE (@Patron IS NULL OR
                                      v.nombre LIKE @Patron ESCAPE N'\'LIKE @Patron ESCAPE N'\')
                                 AND (@Activo IS NULL OR v.activo = @Activo))
                    THROW 50110, N'No se encontraron coincidencias.', 1;

                SELECT v.id_sector, v.nombre, v.distrito, v.tipo_unidad_urbana, v.activo
                FROM ubi.vw_sector v
                WHERE (@Patron IS NULL OR v.nombre LIKE @Patron ESCAPE N'\' LIKE @Patron ESCAPE N'\')
                  AND (@Activo IS NULL OR v.activo = @Activo)
                ORDER BY v.nombre;

                SET @Mensaje = N'Búsqueda exitosa.';
                SET @Respuesta = 1;
                RETURN;
            END

        /********** TIPO 1: REGISTRAR **********/
        IF @Tipo = 1
            BEGIN
                IF @IdDistrito IS NULL OR @IdTipoUnidadUrbana IS NULL OR @Nombre IS NULL
                    THROW 50102, N'Distrito, tipo de unidad urbana, código y nombre son obligatorios.', 1;

                SELECT @DistritoTxt = nombre FROM ubi.distrito WHERE id_distrito = @IdDistrito;
                IF @@ROWCOUNT = 0
                    THROW 50103, N'El distrito no existe.', 1;
                SELECT @TipoTxt = nombre FROM cat.tipo_unidad_urbana WHERE id_tipo_unidad_urbana = @IdTipoUnidadUrbana;
                IF @@ROWCOUNT = 0
                    THROW 50104, N'El tipo de unidad urbana no existe.', 1;

                IF EXISTS (SELECT 1 FROM ubi.sector WHERE id_distrito = @IdDistrito)
                    THROW 50105, N'El código del sector ya está registrado en el distrito.', 1;
                IF EXISTS (SELECT 1 FROM ubi.sector WHERE id_distrito = @IdDistrito AND nombre = @Nombre)
                    THROW 50106, N'El nombre del sector ya está registrado en el distrito.', 1;

                IF @@TRANCOUNT = 0
                    BEGIN
                        BEGIN TRANSACTION; SET @TranPropia = 1;
                    END

                -- Insertar nuevo sector
                INSERT ubi.sector (id_distrito, id_tipo_unidad_urbana, nombre)
                VALUES (@IdDistrito, @IdTipoUnidadUrbana, @Nombre);

                SET @IdSector = CAST(SCOPE_IDENTITY() AS SMALLINT);
                SET @PkValor = CAST(@IdSector AS VARCHAR(60));

                INSERT @Campos (Orden, Campo, ValorAntes, ValorDespues)
                VALUES (1, N'Distrito', NULL, @DistritoTxt),
                       (2, N'Tipo de unidad urbana', NULL, @TipoTxt),
                       (3, N'Nombre', NULL, @Nombre),
                       (4, N'Estado', NULL, N'Activo');

                EXEC seg.sp_auditoria @Esquema = @Esquema, @Tabla = @Tabla, @PkValor = @PkValor,
                     @Accion = 'I', @Usuario = @Usuario, @Campos = @Campos;

                IF @TranPropia = 1 COMMIT TRANSACTION;

                -- Mensaje de salida
                SET @Mensaje = N'Sector registrado.';
                SET @Respuesta = 1;
                RETURN;
            END

        /********** TIPOS 2, 4 y 5: SOBRE UN SECTOR EXISTENTE **********/
        IF @IdSector IS NULL
            THROW 50107, N'Debe indicar el sector.', 1;

        IF @@TRANCOUNT = 0
            BEGIN
                BEGIN TRANSACTION; SET @TranPropia = 1;
            END

        SELECT @DistritoActual = s.id_distrito,
               @DistritoTxtActual = d.nombre,
               @TipoActual = s.id_tipo_unidad_urbana,
               @TipoTxtActual = t.nombre,
               @NombreActual = s.nombre,
               @ActivoActual = s.activo
        FROM ubi.sector AS s WITH (UPDLOCK, HOLDLOCK)
                 JOIN ubi.distrito AS d ON d.id_distrito = s.id_distrito
                 JOIN cat.tipo_unidad_urbana AS t ON t.id_tipo_unidad_urbana = s.id_tipo_unidad_urbana
        WHERE s.id_sector = @IdSector;

        IF @@ROWCOUNT = 0
            THROW 50108, N'El sector no existe.', 1;

        SET @PkValor = CAST(@IdSector AS VARCHAR(60));

        -- Validaciones y valores nuevos según la operación
        IF @Tipo = 2 -- ACTUALIZAR
            BEGIN
                SET @IdDistrito = ISNULL(@IdDistrito, @DistritoActual);
                SET @IdTipoUnidadUrbana = ISNULL(@IdTipoUnidadUrbana, @TipoActual);
                SET @Nombre = ISNULL(@Nombre, @NombreActual);
                SET @ActivoNuevo = @ActivoActual;

                SELECT @DistritoTxt = nombre FROM ubi.distrito WHERE id_distrito = @IdDistrito;
                IF @@ROWCOUNT = 0
                    THROW 50103, N'El distrito no existe.', 1;
                SELECT @TipoTxt = nombre FROM cat.tipo_unidad_urbana WHERE id_tipo_unidad_urbana = @IdTipoUnidadUrbana;
                IF @@ROWCOUNT = 0
                    THROW 50104, N'El tipo de unidad urbana no existe.', 1;

                IF EXISTS (SELECT 1
                           FROM ubi.sector
                           WHERE id_distrito = @IdDistrito
                             AND id_sector <> @IdSector)
                    THROW 50105, N'Ya existe otro sector con ese código en el distrito.', 1;
                IF EXISTS (SELECT 1
                           FROM ubi.sector
                           WHERE id_distrito = @IdDistrito
                             AND nombre = @Nombre
                             AND id_sector <> @IdSector)
                    THROW 50106, N'Ya existe otro sector con ese nombre en el distrito.', 1;
            END
        ELSE
            IF @Tipo = 4 -- ACTIVAR / DESACTIVAR
                BEGIN
                    IF @Activo IS NULL
                        THROW 50111, N'Debe indicar el nuevo estado (@Activo).', 1;
                    IF @ActivoActual = @Activo
                        THROW 50109, N'No se detectaron cambios: el sector ya tiene ese estado.', 1;
                    IF @Activo = 0 AND (EXISTS (SELECT 1 FROM ubi.barrio WHERE id_sector = @IdSector AND activo = 1)
                        OR EXISTS (SELECT 1 FROM ubi.sector_via WHERE id_sector = @IdSector AND activo = 1)
                        OR EXISTS (SELECT 1 FROM ubi.direccion WHERE id_sector = @IdSector AND activo = 1))
                        THROW 50112, N'No se puede desactivar: el sector tiene barrios, vías o direcciones activas.', 1;

                    SET @DistritoTxt = @DistritoTxtActual;
                    SET @TipoTxt = @TipoTxtActual;
                    SET @Nombre = @NombreActual;
                    SET @ActivoNuevo = @Activo;
                END
            ELSE -- 5 = ELIMINAR
                BEGIN
                    IF EXISTS (SELECT 1 FROM ubi.barrio WHERE id_sector = @IdSector)
                        OR EXISTS (SELECT 1 FROM ubi.sector_via WHERE id_sector = @IdSector)
                        OR EXISTS (SELECT 1 FROM ubi.direccion WHERE id_sector = @IdSector)
                        OR EXISTS (SELECT 1 FROM ubi.cuadrante_composicion WHERE id_sector = @IdSector)
                        THROW 50113, N'No se puede eliminar: tiene barrios, vías, direcciones o cuadrantes asociados. Use la baja lógica (Tipo 4).', 1;
                END

        -- Campos a auditar (una sola vez para 2, 4 y 5; al eliminar no hay valores posteriores)
        INSERT @Campos (Orden, Campo, ValorAntes, ValorDespues)
        VALUES (1, N'Distrito', @DistritoTxtActual, IIF(@Tipo = 5, NULL, @DistritoTxt)),
               (2, N'Tipo de unidad urbana', @TipoTxtActual, IIF(@Tipo = 5, NULL, @TipoTxt)),
               (3, N'Nombre', @NombreActual, IIF(@Tipo = 5, NULL, @Nombre)),
               (4, N'Estado', IIF(@ActivoActual = 1, N'Activo', N'Inactivo'),
                IIF(@Tipo = 5, NULL, IIF(@ActivoNuevo = 1, N'Activo', N'Inactivo')));

        -- Operación
        IF @Tipo = 2
            BEGIN
                UPDATE ubi.sector
                SET id_distrito           = @IdDistrito,
                    id_tipo_unidad_urbana = @IdTipoUnidadUrbana,
                    nombre                = @Nombre
                WHERE id_sector = @IdSector
                  AND (id_distrito <> @IdDistrito
                    OR id_tipo_unidad_urbana <> @IdTipoUnidadUrbana
                    OR nombre COLLATE Latin1_General_100_BIN2 <> @Nombre COLLATE Latin1_General_100_BIN2);

                IF @@ROWCOUNT = 0
                    THROW 50109, N'No se detectaron cambios.', 1;

                SET @Mensaje = N'Sector actualizado.';
            END
        ELSE
            IF @Tipo = 4
                BEGIN
                    UPDATE ubi.sector SET activo = @Activo WHERE id_sector = @IdSector;
                    SET @Mensaje = IIF(@Activo = 1, N'Sector activado.', N'Sector desactivado.');
                END
            ELSE
                BEGIN
                    DELETE ubi.sector WHERE id_sector = @IdSector;
                    SET @Mensaje = N'Sector eliminado.';
                END

        SET @Accion = IIF(@Tipo = 5, 'D', 'U');
        EXEC seg.sp_auditoria @Esquema = @Esquema, @Tabla = @Tabla, @PkValor = @PkValor,
             @Accion = @Accion, @Usuario = @Usuario, @Campos = @Campos;

        IF @TranPropia = 1 COMMIT TRANSACTION;
        SET @Respuesta = 1;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @TranPropia = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SET @Respuesta = 0;
        SET @Mensaje = CASE
                           WHEN ERROR_NUMBER() BETWEEN 50100 AND 50199 THEN CAST(ERROR_MESSAGE() AS NVARCHAR(500))
                           WHEN ERROR_NUMBER() IN (2601, 2627) THEN N'Ya existe un sector con el mismo código o nombre.'
                           WHEN ERROR_NUMBER() = 547 THEN N'La operación viola una relación con otros registros.'
                           ELSE N'Error en ubi.sp_sectores (Tipo ' + ISNULL(CAST(@Tipo AS NVARCHAR(3)), N'?') + N'). '
                               + ERROR_MESSAGE() + N' [N.º ' + CAST(ERROR_NUMBER() AS NVARCHAR(10))
                               + N', línea ' + CAST(ERROR_LINE() AS NVARCHAR(10)) + N']'
            END;

        -- Si el llamador tenía su propia transacción y quedó inválida, propagar el error
        IF @TranPropia = 0 AND XACT_STATE() = -1
            THROW;
    END CATCH

END;


DECLARE @Msg NVARCHAR(500), @Ok INT;

    EXEC ubi.sp_sectores
         @Tipo = 1,
         @IdDistrito = 1,
         @IdTipoUnidadUrbana = 1,
         @Codigo = 'S01',
         @Nombre = N'Sector Norte',
         @Usuario = 1,
         @Mensaje = @Msg OUTPUT,
         @Respuesta = @Ok OUTPUT;
SELECT @Ok AS respuesta, @Msg AS mensaje;

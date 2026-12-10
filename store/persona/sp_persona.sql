/*==============================================================================
    per.sp_personas
     @Tipo 1 : registra. Requiere @TipoPersona (N/J), @IdTipoDocumento, @NumeroDocumento y los
               datos de su tipo (natural: apellido paterno y nombres | jurídica: razón social)
     @Tipo 2 : actualiza. REEMPLAZA todos los datos (el formulario envía el registro completo);
               el tipo de persona no se puede cambiar
     @Tipo 3 : busca por @Buscar (nombre o documento), opcional @TipoPersona y @Activo (máx. 200)
     @Tipo 4 : activa / desactiva (@Activo)
     @Tipo 5 : elimina (solo si no tiene registros asociados)
     @Tipo 6 : devuelve el detalle completo de @IdPersona
     En 1, 2, 4 y 5 se requiere @Usuario (usuario activo y no bloqueado)
==============================================================================*/
CREATE OR ALTER PROCEDURE per.sp_personas
    -- Tipo de operación
    @Tipo TINYINT,
    @IdPersona INT = NULL,
    @TipoPersona CHAR(1) = NULL,
    @IdTipoDocumento TINYINT = NULL,
    @NumeroDocumento VARCHAR(15) = NULL,
    -- persona natural
    @ApellidoPaterno NVARCHAR(60) = NULL,
    @ApellidoMaterno NVARCHAR(60) = NULL,
    @Nombres NVARCHAR(100) = NULL,
    @FechaNacimiento DATE = NULL,
    @Sexo CHAR(1) = NULL,
    @IdEstadoCivil TINYINT = NULL,
    @FechaFallecimiento DATE = NULL,
    -- persona jurídica
    @RazonSocial NVARCHAR(200) = NULL,
    @NombreComercial NVARCHAR(200) = NULL,
    @IdTipoEntidad TINYINT = NULL,
    @FechaConstitucion DATE = NULL,
    -- búsqueda y estado
    @Buscar NVARCHAR(200) = NULL,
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

    DECLARE @Esquema SYSNAME = N'per', @Tabla SYSNAME = N'persona';
    DECLARE @PkValor VARCHAR(60), @Accion CHAR(1);
    DECLARE @Campos seg.CamposAuditoria;
    DECLARE @TranPropia BIT = 0;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE);
    DECLARE @Patron NVARCHAR(300);
    DECLARE @CodDoc CHAR(1), @LongMin TINYINT, @LongMax TINYINT, @SoloNum BIT;
    DECLARE @TipoDocTxt NVARCHAR(60), @EstadoCivilTxt NVARCHAR(30), @TipoEntidadTxt NVARCHAR(80), @ActivoNuevo BIT;

    -- Valores actuales (antes) de la persona, con el texto legible de los catálogos
    DECLARE @Act TABLE
                 (
                     tipo_persona        CHAR(1),
                     id_tipo_documento   TINYINT,
                     tipo_documento      NVARCHAR(60),
                     numero_documento    VARCHAR(15),
                     activo              BIT,
                     apellido_paterno    NVARCHAR(60),
                     apellido_materno    NVARCHAR(60),
                     nombres             NVARCHAR(100),
                     fecha_nacimiento    DATE,
                     sexo                CHAR(1),
                     id_estado_civil     TINYINT,
                     estado_civil        NVARCHAR(30),
                     fecha_fallecimiento DATE,
                     razon_social        NVARCHAR(200),
                     nombre_comercial    NVARCHAR(200),
                     id_tipo_entidad     TINYINT,
                     tipo_entidad        NVARCHAR(80),
                     fecha_constitucion  DATE
                 );

    BEGIN TRY
        IF @Tipo IS NULL OR @Tipo NOT IN (1, 2, 3, 4, 5, 6)
            THROW 50130, N'Tipo de operación inválido.', 1;

        SET @TipoPersona = UPPER(NULLIF(LTRIM(RTRIM(@TipoPersona)), ''));
        SET @NumeroDocumento = UPPER(NULLIF(LTRIM(RTRIM(@NumeroDocumento)), ''));
        SET @ApellidoPaterno = NULLIF(LTRIM(RTRIM(@ApellidoPaterno)), N'');
        SET @ApellidoMaterno = NULLIF(LTRIM(RTRIM(@ApellidoMaterno)), N'');
        SET @Nombres = NULLIF(LTRIM(RTRIM(@Nombres)), N'');
        SET @Sexo = UPPER(NULLIF(LTRIM(RTRIM(@Sexo)), ''));
        SET @RazonSocial = NULLIF(LTRIM(RTRIM(@RazonSocial)), N'');
        SET @NombreComercial = NULLIF(LTRIM(RTRIM(@NombreComercial)), N'');
        SET @Buscar = NULLIF(LTRIM(RTRIM(@Buscar)), N'');

        IF @Tipo IN (1, 2, 4, 5)
            AND NOT EXISTS (SELECT 1 FROM seg.usuario WHERE id_usuario = @Usuario AND activo = 1 AND bloqueado = 0)
            THROW 50131, N'Usuario no válido, inactivo o bloqueado.', 1;

        /********** TIPO 3: BUSCAR **********/
        IF @Tipo = 3
            BEGIN
                SET @Patron = IIF(@Buscar IS NULL, NULL, N'%' +
                                                         REPLACE(REPLACE(REPLACE(@Buscar, N'\', N'\\'), N'%', N'\%'),
                                                                 N'_', N'\_') +
                                                         N'%');

                IF NOT EXISTS (SELECT 1
                               FROM per.vw_persona v
                               WHERE (@Patron IS NULL OR v.nombre_completo LIKE @Patron ESCAPE N'\'
                                   OR v.numero_documento LIKE @Patron ESCAPE N'\')
                                 AND (@TipoPersona IS NULL OR v.tipo_persona = @TipoPersona)
                                 AND (@Activo IS NULL OR v.activo = @Activo))
                    THROW 50132, N'No se encontraron coincidencias.', 1;

                SELECT TOP (200) v.id_persona,
                                 v.tipo_persona,
                                 v.tipo_documento,
                                 v.numero_documento,
                                 v.nombre_completo,
                                 v.activo
                FROM per.vw_persona v
                WHERE (@Patron IS NULL OR v.nombre_completo LIKE @Patron ESCAPE N'\'
                    OR v.numero_documento LIKE @Patron ESCAPE N'\')
                  AND (@TipoPersona IS NULL OR v.tipo_persona = @TipoPersona)
                  AND (@Activo IS NULL OR v.activo = @Activo)
                ORDER BY v.nombre_completo;

                SET @Mensaje = N'Búsqueda exitosa.';
                SET @Respuesta = 1;
                RETURN;
            END

        /********** TIPO 6: OBTENER DETALLE **********/
        IF @Tipo = 6
            BEGIN
                IF @IdPersona IS NULL
                    THROW 50133, N'Debe indicar la persona.', 1;
                IF NOT EXISTS (SELECT 1 FROM per.vw_persona_detalle WHERE id_persona = @IdPersona)
                    THROW 50134, N'La persona no existe.', 1;

                SELECT d.* FROM per.vw_persona_detalle d WHERE d.id_persona = @IdPersona;

                SET @Mensaje = N'Consulta exitosa.';
                SET @Respuesta = 1;
                RETURN;
            END

        /********** TIPOS 1, 2, 4 y 5 **********/
        IF @Tipo = 1
            SET @IdPersona = NULL;

        IF @Tipo IN (2, 4, 5)
            BEGIN
                IF @IdPersona IS NULL
                    THROW 50133, N'Debe indicar la persona.', 1;

                IF @@TRANCOUNT = 0
                    BEGIN
                        BEGIN TRANSACTION; SET @TranPropia = 1;
                    END

                INSERT @Act
                SELECT p.tipo_persona,
                       p.id_tipo_documento,
                       td.nombre,
                       p.numero_documento,
                       p.activo,
                       n.apellido_paterno,
                       n.apellido_materno,
                       n.nombres,
                       n.fecha_nacimiento,
                       n.sexo,
                       n.id_estado_civil,
                       ec.nombre,
                       n.fecha_fallecimiento,
                       j.razon_social,
                       j.nombre_comercial,
                       j.id_tipo_entidad,
                       te.nombre,
                       j.fecha_constitucion
                FROM per.persona AS p WITH (UPDLOCK, HOLDLOCK)
                         JOIN cat.tipo_documento_identidad AS td ON td.id_tipo_documento = p.id_tipo_documento
                         LEFT JOIN per.persona_natural AS n ON n.id_persona = p.id_persona
                         LEFT JOIN cat.estado_civil AS ec ON ec.id_estado_civil = n.id_estado_civil
                         LEFT JOIN per.persona_juridica AS j ON j.id_persona = p.id_persona
                         LEFT JOIN per.tipo_entidad_juridica AS te ON te.id_tipo_entidad = j.id_tipo_entidad
                WHERE p.id_persona = @IdPersona;

                IF @@ROWCOUNT = 0
                    THROW 50134, N'La persona no existe.', 1;

                SET @PkValor = CAST(@IdPersona AS VARCHAR(60));
            END

        IF @Tipo IN (1, 2) -- REGISTRAR / ACTUALIZAR: validaciones de datos
            BEGIN
                IF @Tipo = 2
                    BEGIN
                        IF @TipoPersona IS NULL
                            SELECT @TipoPersona = tipo_persona FROM @Act;
                        ELSE
                            IF @TipoPersona <> (SELECT tipo_persona FROM @Act)
                                THROW 50135, N'No se puede cambiar el tipo de persona (natural / jurídica).', 1;
                        SELECT @ActivoNuevo = activo FROM @Act;
                    END
                ELSE
                    SET @ActivoNuevo = 1;

                IF @TipoPersona IS NULL OR @TipoPersona NOT IN ('N', 'J')
                    THROW 50136, N'El tipo de persona debe ser N (natural) o J (jurídica).', 1;
                IF @IdTipoDocumento IS NULL OR @NumeroDocumento IS NULL
                    THROW 50137, N'El tipo y el número de documento son obligatorios.', 1;

                SELECT @CodDoc = codigo,
                       @LongMin = longitud_min,
                       @LongMax = longitud_max,
                       @SoloNum = solo_numerico,
                       @TipoDocTxt = nombre
                FROM cat.tipo_documento_identidad
                WHERE id_tipo_documento = @IdTipoDocumento;
                IF @@ROWCOUNT = 0
                    THROW 50138, N'El tipo de documento no existe.', 1;
                IF LEN(@NumeroDocumento) NOT BETWEEN @LongMin AND @LongMax
                    THROW 50139, N'La longitud del número de documento no corresponde al tipo de documento.', 1;
                IF @SoloNum = 1 AND @NumeroDocumento LIKE '%[^0-9]%'
                    THROW 50140, N'El número de documento debe contener solo dígitos.', 1;
                IF @CodDoc = '6' AND cat.fn_ruc_valido(@NumeroDocumento) = 0
                    THROW 50141, N'El RUC no es válido.', 1;
                IF @TipoPersona = 'J' AND @CodDoc <> '6'
                    THROW 50142, N'La persona jurídica debe identificarse con RUC.', 1;
                IF EXISTS (SELECT 1
                           FROM per.persona
                           WHERE id_tipo_documento = @IdTipoDocumento
                             AND numero_documento = @NumeroDocumento
                             AND id_persona <> ISNULL(@IdPersona, 0))
                    THROW 50143, N'Ya existe una persona con ese tipo y número de documento.', 1;

                IF @TipoPersona = 'N'
                    BEGIN
                        IF @ApellidoPaterno IS NULL OR @Nombres IS NULL
                            THROW 50144, N'El apellido paterno y los nombres son obligatorios.', 1;
                        IF @Sexo IS NOT NULL AND @Sexo NOT IN ('M', 'F')
                            THROW 50145, N'El sexo debe ser M o F.', 1;
                        IF @FechaNacimiento IS NOT NULL AND (@FechaNacimiento < '19000101' OR @FechaNacimiento > @Hoy)
                            THROW 50146, N'La fecha de nacimiento no es válida.', 1;
                        IF @FechaFallecimiento IS NOT NULL
                            AND
                           (@FechaFallecimiento > @Hoy OR @FechaFallecimiento < ISNULL(@FechaNacimiento, '19000101'))
                            THROW 50147, N'La fecha de fallecimiento no es válida.', 1;
                        IF @IdEstadoCivil IS NOT NULL
                            BEGIN
                                SELECT @EstadoCivilTxt = nombre
                                FROM cat.estado_civil
                                WHERE id_estado_civil = @IdEstadoCivil;
                                IF @@ROWCOUNT = 0
                                    THROW 50148, N'El estado civil no existe.', 1;
                            END
                    END
                ELSE
                    BEGIN
                        IF @RazonSocial IS NULL
                            THROW 50149, N'La razón social es obligatoria.', 1;
                        IF @FechaConstitucion IS NOT NULL AND
                           (@FechaConstitucion < '18000101' OR @FechaConstitucion > @Hoy)
                            THROW 50150, N'La fecha de constitución no es válida.', 1;
                        IF @IdTipoEntidad IS NOT NULL
                            BEGIN
                                SELECT @TipoEntidadTxt = nombre
                                FROM per.tipo_entidad_juridica
                                WHERE id_tipo_entidad = @IdTipoEntidad;
                                IF @@ROWCOUNT = 0
                                    THROW 50151, N'El tipo de entidad no existe.', 1;
                            END
                    END
            END
        ELSE
            IF @Tipo = 4 -- ACTIVAR / DESACTIVAR
                BEGIN
                    IF @Activo IS NULL
                        THROW 50152, N'Debe indicar el nuevo estado (@Activo).', 1;
                    IF EXISTS (SELECT 1 FROM @Act WHERE activo = @Activo)
                        THROW 50153, N'No se detectaron cambios: la persona ya tiene ese estado.', 1;
                    IF @Activo = 0 AND (EXISTS (SELECT 1 FROM seg.usuario WHERE id_persona = @IdPersona AND activo = 1)
                        OR EXISTS (SELECT 1 FROM per.contribuyente WHERE id_persona = @IdPersona AND activo = 1))
                        THROW 50154, N'No se puede desactivar: la persona tiene un usuario o contribuyente activo.', 1;

                    SELECT @TipoPersona = tipo_persona,
                           @IdTipoDocumento = id_tipo_documento,
                           @TipoDocTxt = tipo_documento,
                           @NumeroDocumento = numero_documento,
                           @ApellidoPaterno = apellido_paterno,
                           @ApellidoMaterno = apellido_materno,
                           @Nombres = nombres,
                           @FechaNacimiento = fecha_nacimiento,
                           @Sexo = sexo,
                           @IdEstadoCivil = id_estado_civil,
                           @EstadoCivilTxt = estado_civil,
                           @FechaFallecimiento = fecha_fallecimiento,
                           @RazonSocial = razon_social,
                           @NombreComercial = nombre_comercial,
                           @IdTipoEntidad = id_tipo_entidad,
                           @TipoEntidadTxt = tipo_entidad,
                           @FechaConstitucion = fecha_constitucion
                    FROM @Act;
                    SET @ActivoNuevo = @Activo;
                END
            ELSE -- 5 = ELIMINAR
                BEGIN
                    IF EXISTS (SELECT 1 FROM per.contribuyente WHERE id_persona = @IdPersona)
                        OR EXISTS (SELECT 1 FROM seg.usuario WHERE id_persona = @IdPersona)
                        OR EXISTS (SELECT 1 FROM per.domicilio WHERE id_persona = @IdPersona)
                        OR EXISTS (SELECT 1 FROM per.contacto WHERE id_persona = @IdPersona)
                        OR EXISTS (SELECT 1 FROM per.representante WHERE id_persona_representante = @IdPersona)
                        OR EXISTS (SELECT 1 FROM per.contribuyente_miembro WHERE id_persona = @IdPersona)
                        THROW 50155, N'No se puede eliminar: la persona tiene contribuyente, usuario, domicilios, contactos o vínculos asociados. Use la baja lógica (Tipo 4).', 1;

                    SELECT @TipoPersona = tipo_persona FROM @Act;
                END

        -- Campos a auditar (una sola vez para 1, 2, 4 y 5). Orden: 1-3 comunes, 10-19 natural, 20-29 jurídica, 90 estado
        INSERT @Campos (Orden, Campo, ValorAntes, ValorDespues)
        SELECT v.Orden, v.Campo, v.Antes, IIF(@Tipo = 5, NULL, v.Despues)
        FROM (VALUES (1)) AS d (x)
                 LEFT JOIN @Act AS a ON 1 = 1
                 CROSS APPLY (VALUES (1, N'Tipo de persona',
                                      CASE a.tipo_persona WHEN 'N' THEN N'Natural' WHEN 'J' THEN N'Jurídica' END,
                                      CASE @TipoPersona WHEN 'N' THEN N'Natural' WHEN 'J' THEN N'Jurídica' END),
                                     (2, N'Tipo de documento', a.tipo_documento, @TipoDocTxt),
                                     (3, N'Número de documento', a.numero_documento, @NumeroDocumento),
                                     (10, N'Apellido paterno', a.apellido_paterno, @ApellidoPaterno),
                                     (11, N'Apellido materno', a.apellido_materno, @ApellidoMaterno),
                                     (12, N'Nombres', a.nombres, @Nombres),
                                     (13, N'Fecha de nacimiento', CONVERT(NVARCHAR(10), a.fecha_nacimiento, 23),
                                      CONVERT(NVARCHAR(10), @FechaNacimiento, 23)),
                                     (14, N'Sexo',
                                      CASE a.sexo WHEN 'M' THEN N'Masculino' WHEN 'F' THEN N'Femenino' END,
                                      CASE @Sexo WHEN 'M' THEN N'Masculino' WHEN 'F' THEN N'Femenino' END),
                                     (15, N'Estado civil', a.estado_civil, @EstadoCivilTxt),
                                     (16, N'Fecha de fallecimiento', CONVERT(NVARCHAR(10), a.fecha_fallecimiento, 23),
                                      CONVERT(NVARCHAR(10), @FechaFallecimiento, 23)),
                                     (20, N'Razón social', a.razon_social, @RazonSocial),
                                     (21, N'Nombre comercial', a.nombre_comercial, @NombreComercial),
                                     (22, N'Tipo de entidad', a.tipo_entidad, @TipoEntidadTxt),
                                     (23, N'Fecha de constitución', CONVERT(NVARCHAR(10), a.fecha_constitucion, 23),
                                      CONVERT(NVARCHAR(10), @FechaConstitucion, 23)),
                                     (90, N'Estado',
                                      CASE a.activo WHEN 1 THEN N'Activo' WHEN 0 THEN N'Inactivo' END,
                                      CASE @ActivoNuevo
                                          WHEN 1 THEN N'Activo'
                                          WHEN 0 THEN N'Inactivo' END)) AS v (Orden, Campo, Antes, Despues)
        WHERE v.Orden < 10
           OR v.Orden = 90
           OR (@TipoPersona = 'N' AND v.Orden BETWEEN 10 AND 19)
           OR (@TipoPersona = 'J' AND v.Orden BETWEEN 20 AND 29);

        IF @Tipo IN (2, 4)
            AND NOT EXISTS (SELECT 1 FROM seg.fn_ArmarAuditoria('U', @Campos) WHERE ValorAntes IS NOT NULL)
            THROW 50153, N'No se detectaron cambios.', 1;

        -- Operación
        IF @Tipo = 1
            BEGIN
                IF @@TRANCOUNT = 0
                    BEGIN
                        BEGIN TRANSACTION; SET @TranPropia = 1;
                    END

                INSERT per.persona (tipo_persona, id_tipo_documento, numero_documento, creado_por)
                VALUES (@TipoPersona, @IdTipoDocumento, @NumeroDocumento, @Usuario);

                SET @IdPersona = CAST(SCOPE_IDENTITY() AS INT);

                IF @TipoPersona = 'N'
                    INSERT per.persona_natural (id_persona, apellido_paterno, apellido_materno, nombres,
                                                fecha_nacimiento, sexo, id_estado_civil, fecha_fallecimiento)
                    VALUES (@IdPersona, @ApellidoPaterno, @ApellidoMaterno, @Nombres,
                            @FechaNacimiento, @Sexo, @IdEstadoCivil, @FechaFallecimiento);
                ELSE
                    INSERT per.persona_juridica (id_persona, razon_social, nombre_comercial, id_tipo_entidad,
                                                 fecha_constitucion)
                    VALUES (@IdPersona, @RazonSocial, @NombreComercial, @IdTipoEntidad, @FechaConstitucion);

                SET @Mensaje = N'Persona registrada.';
            END
        ELSE
            IF @Tipo = 2
                BEGIN
                    UPDATE per.persona
                    SET id_tipo_documento = @IdTipoDocumento,
                        numero_documento  = @NumeroDocumento,
                        modificado_por    = @Usuario,
                        modificado_en     = SYSDATETIME()
                    WHERE id_persona = @IdPersona;

                    IF @TipoPersona = 'N'
                        UPDATE per.persona_natural
                        SET apellido_paterno    = @ApellidoPaterno,
                            apellido_materno    = @ApellidoMaterno,
                            nombres             = @Nombres,
                            fecha_nacimiento    = @FechaNacimiento,
                            sexo                = @Sexo,
                            id_estado_civil     = @IdEstadoCivil,
                            fecha_fallecimiento = @FechaFallecimiento
                        WHERE id_persona = @IdPersona;
                    ELSE
                        UPDATE per.persona_juridica
                        SET razon_social       = @RazonSocial,
                            nombre_comercial   = @NombreComercial,
                            id_tipo_entidad    = @IdTipoEntidad,
                            fecha_constitucion = @FechaConstitucion
                        WHERE id_persona = @IdPersona;

                    SET @Mensaje = N'Persona actualizada.';
                END
            ELSE
                IF @Tipo = 4
                    BEGIN
                        UPDATE per.persona
                        SET activo         = @Activo,
                            modificado_por = @Usuario,
                            modificado_en  = SYSDATETIME()
                        WHERE id_persona = @IdPersona;

                        SET @Mensaje = IIF(@Activo = 1, N'Persona activada.', N'Persona desactivada.');
                    END
                ELSE
                    BEGIN
                        DELETE per.persona_natural WHERE id_persona = @IdPersona;
                        DELETE per.persona_juridica WHERE id_persona = @IdPersona;
                        DELETE per.persona WHERE id_persona = @IdPersona;

                        SET @Mensaje = N'Persona eliminada.';
                    END

        SET @PkValor = CAST(@IdPersona AS VARCHAR(60));
        SET @Accion = CASE @Tipo WHEN 1 THEN 'I' WHEN 5 THEN 'D' ELSE 'U' END;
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
                           WHEN ERROR_NUMBER() IN (2601, 2627)
                               THEN N'Ya existe una persona con ese tipo y número de documento.'
                           WHEN ERROR_NUMBER() = 547 THEN N'La operación viola una relación con otros registros.'
                           ELSE N'Error en per.sp_personas (Tipo ' + ISNULL(CAST(@Tipo AS NVARCHAR(3)), N'?') + N'). '
                               + ERROR_MESSAGE() + N' [N.º ' + CAST(ERROR_NUMBER() AS NVARCHAR(10))
                               + N', línea ' + CAST(ERROR_LINE() AS NVARCHAR(10)) + N']'
            END;

        IF @TranPropia = 0 AND XACT_STATE() = -1
            THROW;
    END CATCH
END;
GO



DECLARE @Mensaje NVARCHAR(500);
DECLARE @Respuesta INT;

EXEC per.sp_personas
     @Tipo = 1,
     @TipoPersona = 'N',
     @IdTipoDocumento = 1,
     @NumeroDocumento = '70555743',
     @ApellidoPaterno = N'MANTILLA',
     @ApellidoMaterno = N'MIÑANO',
     @Nombres = N'JHONATAN',
     @FechaNacimiento = '1995-03-19',
     @Sexo = 'M',
     @IdEstadoCivil = 1,
     @Usuario = 1,
     @Mensaje = @Mensaje OUTPUT,
     @Respuesta = @Respuesta OUTPUT;

SELECT @Respuesta AS Respuesta,
       @Mensaje   AS Mensaje;



DECLARE @Mensaje NVARCHAR(500);
DECLARE @Respuesta INT;

EXEC per.sp_personas
    @Tipo = 2,
    @IdPersona = 1,
    @TipoPersona = 'N',
    @IdTipoDocumento = 1,
    @NumeroDocumento = '70555743',
    @ApellidoPaterno = N'MANTILLA',
    @ApellidoMaterno = N'MIÑANO',
    @Nombres = N'JHONATAN ALBERTO',
    @FechaNacimiento = '1995-03-19',
    @Sexo = 'M',
    @IdEstadoCivil = 2,
    @FechaFallecimiento = NULL,
    @Usuario = 1,
    @Mensaje = @Mensaje OUTPUT,
    @Respuesta = @Respuesta OUTPUT;

SELECT
    @Respuesta AS Respuesta,
    @Mensaje AS Mensaje;


DECLARE @Mensaje NVARCHAR(500);
DECLARE @Respuesta INT;

EXEC per.sp_personas
    @Tipo = 3,
    @Buscar = 'MANTILLA',
    @TipoPersona = 'N',
    @Activo = 1,
    @Mensaje = @Mensaje OUTPUT,
    @Respuesta = @Respuesta OUTPUT;

SELECT @Respuesta AS Respuesta,
       @Mensaje AS Mensaje;


DECLARE @Mensaje NVARCHAR(500);
DECLARE @Respuesta INT;

EXEC per.sp_personas
    @Tipo = 4,
    @IdPersona = 1,
    @Activo = 1,
    @Usuario = 1,
    @Mensaje = @Mensaje OUTPUT,
    @Respuesta = @Respuesta OUTPUT;

SELECT
    @Respuesta AS Respuesta,
    @Mensaje AS Mensaje;



DECLARE @Mensaje NVARCHAR(500);
DECLARE @Respuesta INT;

EXEC per.sp_personas
    @Tipo = 4,
    @IdPersona = 1,
    @Activo = 0,
    @Usuario = 1,
    @Mensaje = @Mensaje OUTPUT,
    @Respuesta = @Respuesta OUTPUT;

SELECT
    @Respuesta AS Respuesta,
    @Mensaje AS Mensaje;



DECLARE @Mensaje NVARCHAR(500);
DECLARE @Respuesta INT;

EXEC per.sp_personas
    @Tipo = 5,
    @IdPersona = 1,
    @Usuario = 1,
    @Mensaje = @Mensaje OUTPUT,
    @Respuesta = @Respuesta OUTPUT;

SELECT
    @Respuesta AS Respuesta,
    @Mensaje AS Mensaje;




select * from seg.auditoria